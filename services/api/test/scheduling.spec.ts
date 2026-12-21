import { describe, expect, it } from "vitest";
import { ROLE_PERMISSIONS, type Permission, type Role } from "@clinicflow/shared";
import type { AuthService, Principal } from "../src/auth/auth.service";
import { ClinicService } from "../src/clinic/clinic.service";
import { MemoryClinicStore } from "../src/clinic/memory-store";
import { QueueEvents, type QueueEvent } from "../src/clinic/queue-events";
import { QueueGateway, type QueueSocket } from "../src/clinic/queue.gateway";
import { SchedulingService, canTransition } from "../src/clinic/scheduling.service";
import { MemoryDocumentStorage } from "../src/clinic/storage";

const ORG = "11111111-1111-4111-8111-111111111111";
const OTHER_ORG = "99999999-9999-4999-8999-999999999999";
const FACILITY = "22222222-2222-4222-8222-222222222222";
const DEPARTMENT = "33333333-3333-4333-8333-333333333333";
const ROOM = "44444444-4444-4444-8444-444444444444";
/** Monday. Facility Asia/Dhaka = UTC+6, so 09:00 local = 03:00Z. */
const DATE = "2027-01-04";

function principal(role: Role, organizationId: string = ORG): Principal {
  return {
    userId: "55555555-5555-4555-8555-555555555555",
    organizationId,
    membershipId: "66666666-6666-4666-8666-666666666666",
    sessionId: "77777777-7777-4777-8777-777777777777",
    email: `${role}@example.com`,
    displayName: role,
    roles: [{ role, facilityId: null, permissions: [...ROLE_PERMISSIONS[role]] as Permission[] }],
  };
}

interface Setup {
  store: MemoryClinicStore;
  clinic: ClinicService;
  scheduling: SchedulingService;
  events: QueueEvents;
  practitionerId: string;
  patientIds: string[];
}

async function setup(maxPatients: number | null = 10): Promise<Setup> {
  const store = new MemoryClinicStore();
  store.facilities.push({
    id: FACILITY,
    organizationId: ORG,
    name: "Main Chamber",
    timezone: "Asia/Dhaka",
    status: "active",
  });
  store.departments.push({ id: DEPARTMENT, organizationId: ORG, facilityId: FACILITY });
  store.rooms.push({
    id: ROOM,
    organizationId: ORG,
    facilityId: FACILITY,
    departmentId: DEPARTMENT,
    name: "Room 1",
  });
  const clinic = new ClinicService(store, new MemoryDocumentStorage());
  const events = new QueueEvents();
  const scheduling = new SchedulingService(store, events);
  const admin = principal("clinic_administrator");
  const practitioner = await clinic.createPractitioner(admin, {
    fullName: "Dr. Scheduling",
    title: "Dr.",
    specialty: "Medicine",
  });
  const practitionerId = practitioner.id as string;
  await clinic.addAssignment(admin, practitionerId, {
    facilityId: FACILITY,
    departmentId: DEPARTMENT,
    roomId: ROOM,
    isPrimary: true,
  });
  await clinic.addAvailability(admin, practitionerId, {
    facilityId: FACILITY,
    dayOfWeek: 1, // Monday
    startsAt: "09:00",
    endsAt: "11:00",
    slotMinutes: 30,
    maxPatients,
  });
  const receptionist = principal("receptionist");
  const patientIds: string[] = [];
  for (const [index, name] of ["Ayesha Rahman", "Karim Uddin", "Fatema Begum"].entries()) {
    const patient = await clinic.registerPatient(receptionist, {
      fullName: name,
      phone: `+880171234560${index}`,
      contacts: [],
      identifiers: [],
      confirmDuplicate: false,
    });
    patientIds.push(patient.id as string);
  }
  return { store, clinic, scheduling, events, practitionerId, patientIds };
}

function bookInput(
  s: Setup,
  patientIndex: number,
  localStart: string,
  extra: Record<string, unknown> = {},
): never {
  const [hour, minute] = localStart.split(":").map(Number);
  const startsAt = new Date(Date.UTC(2027, 0, 4, hour - 6, minute));
  const endsAt = new Date(startsAt.getTime() + 30 * 60_000);
  return {
    patientId: s.patientIds[patientIndex],
    practitionerId: s.practitionerId,
    facilityId: FACILITY,
    departmentId: DEPARTMENT,
    roomId: ROOM,
    startsAt: startsAt.toISOString(),
    endsAt: endsAt.toISOString(),
    source: "booked",
    reasonCategory: "consultation",
    status: "confirmed",
    priority: 0,
    availabilityOverride: false,
    capacityOverride: false,
    ...extra,
  } as never;
}

describe("appointment slots", () => {
  it("converts facility-local slots to UTC and excludes booked conflicts", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    await s.scheduling.createAppointment(receptionist, bookInput(s, 0, "09:00"));
    const result = await s.scheduling.availableSlots(receptionist, {
      practitionerId: s.practitionerId,
      facilityId: FACILITY,
      from: DATE,
      to: DATE,
    });
    const days = result.days as Array<{
      sessions: Array<{
        slots: Array<{ localStart: string; startsAt: string; booked: boolean; available: boolean }>;
      }>;
    }>;
    const slots = days[0].sessions[0].slots;
    expect(slots[0]).toMatchObject({
      localStart: "09:00",
      startsAt: "2027-01-04T03:00:00.000Z",
      booked: true,
      available: false,
    });
    expect(slots[1]).toMatchObject({ localStart: "09:30", booked: false, available: true });
  });
});

describe("booking conflicts", () => {
  it("rejects overlap, outside availability and leave days; override is audited", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    await s.scheduling.createAppointment(receptionist, bookInput(s, 0, "09:00"));
    await expect(
      s.scheduling.createAppointment(receptionist, bookInput(s, 1, "09:15")),
    ).rejects.toMatchObject({ statusCode: 409 });
    await expect(
      s.scheduling.createAppointment(receptionist, bookInput(s, 1, "12:00")),
    ).rejects.toMatchObject({
      statusCode: 409,
      details: { code: "outside_availability" },
    });
    const overridden = await s.scheduling.createAppointment(
      receptionist,
      bookInput(s, 1, "12:00", { availabilityOverride: true }),
    );
    expect(overridden.status).toBe("confirmed");

    const admin = principal("clinic_administrator");
    await s.clinic.addException(admin, s.practitionerId, {
      kind: "leave",
      startsOn: "2027-01-11",
      endsOn: "2027-01-11",
    });
    await expect(
      s.scheduling.createAppointment(receptionist, {
        ...(bookInput(s, 2, "09:00") as Record<string, unknown>),
        startsAt: "2027-01-11T03:00:00.000Z",
        endsAt: "2027-01-11T03:30:00.000Z",
      } as never),
    ).rejects.toMatchObject({
      statusCode: 409,
      details: { code: "practitioner_unavailable" },
    });
  });

  it("rejects bookings beyond session capacity", async () => {
    const s = await setup(1);
    const receptionist = principal("receptionist");
    await s.scheduling.createAppointment(receptionist, bookInput(s, 0, "09:00"));
    await expect(
      s.scheduling.createAppointment(receptionist, bookInput(s, 1, "09:30")),
    ).rejects.toMatchObject({ statusCode: 409, details: { code: "capacity_full" } });
    const overridden = await s.scheduling.createAppointment(
      receptionist,
      bookInput(s, 1, "09:30", { capacityOverride: true }),
    );
    expect(overridden.status).toBe("confirmed");
  });

  it("idempotent create retry returns the same appointment", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    const input = bookInput(s, 0, "09:00", { idempotencyKey: "retry-key-1234" });
    const first = await s.scheduling.createAppointment(receptionist, input);
    const retry = await s.scheduling.createAppointment(receptionist, input);
    expect(retry.id).toBe(first.id);
    expect(retry.idempotentReplay).toBe(true);
    expect(s.store.appointments).toHaveLength(1);
  });
});

describe("lifecycle, reschedule, cancel, reminders", () => {
  it("enforces transitions and schedules reminders on confirm", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    expect(canTransition("requested", "checked_in")).toBe(false);
    const requested = await s.scheduling.createAppointment(
      receptionist,
      bookInput(s, 0, "09:00", { status: "requested" }),
    );
    expect(requested.remindersScheduled).toBe(0);
    await expect(s.scheduling.checkIn(receptionist, requested.id as string)).rejects.toMatchObject({
      statusCode: 409,
      details: { code: "invalid_transition" },
    });
    const confirmed = await s.scheduling.confirmAppointment(receptionist, requested.id as string);
    expect(confirmed.status).toBe("confirmed");
    expect(confirmed.remindersScheduled).toBe(2); // 24h + 2h
    const view = await s.scheduling.getAppointment(receptionist, requested.id as string);
    const reminders = view.reminders as Array<{ status: string; channel: string }>;
    expect(reminders).toHaveLength(2);
    expect(reminders.every((r) => r.status === "scheduled" && r.channel === "sms")).toBe(true);
  });

  it("confirm honours caller reminder offsets, including none", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    const oneReminder = await s.scheduling.createAppointment(
      receptionist,
      bookInput(s, 0, "09:00", { status: "requested" }),
    );
    const confirmedOne = await s.scheduling.confirmAppointment(
      receptionist,
      oneReminder.id as string,
      {},
      [2 * 60],
    );
    expect(confirmedOne.remindersScheduled).toBe(1);

    const noReminder = await s.scheduling.createAppointment(
      receptionist,
      bookInput(s, 1, "09:30", { status: "requested" }),
    );
    const confirmedNone = await s.scheduling.confirmAppointment(
      receptionist,
      noReminder.id as string,
      {},
      [],
    );
    expect(confirmedNone.remindersScheduled).toBe(0);
    const view = await s.scheduling.getAppointment(receptionist, noReminder.id as string);
    expect(view.reminders).toHaveLength(0);
  });

  it("reschedule preserves old time in history and reschedules reminders", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    const booked = await s.scheduling.createAppointment(receptionist, bookInput(s, 0, "09:00"));
    const moved = await s.scheduling.rescheduleAppointment(receptionist, booked.id as string, {
      startsAt: "2027-01-04T04:00:00.000Z", // 10:00 local
      endsAt: "2027-01-04T04:30:00.000Z",
      availabilityOverride: false,
      capacityOverride: false,
    });
    expect(moved.startsAt).toBe("2027-01-04T04:00:00.000Z");
    const view = await s.scheduling.getAppointment(receptionist, booked.id as string);
    const history = view.history as Array<{ metadata: Record<string, unknown> | null }>;
    const reschedule = history.find((h) => h.metadata?.rescheduled);
    expect(reschedule?.metadata).toMatchObject({
      oldStartsAt: "2027-01-04T03:00:00.000Z",
      newStartsAt: "2027-01-04T04:00:00.000Z",
    });
    const reminders = view.reminders as Array<{ status: string }>;
    expect(reminders.filter((r) => r.status === "cancelled")).toHaveLength(2);
    expect(reminders.filter((r) => r.status === "scheduled")).toHaveLength(2);
  });

  it("cancel cleans up queue entry and reminders", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    const booked = await s.scheduling.createAppointment(receptionist, bookInput(s, 0, "09:00"));
    await s.scheduling.checkIn(receptionist, booked.id as string);
    const cancelled = await s.scheduling.cancelAppointment(
      receptionist,
      booked.id as string,
      "patient called",
    );
    expect(cancelled.status).toBe("cancelled");
    expect(cancelled.remindersCancelled).toBe(2);
    expect(s.store.queueEntries[0].status).toBe("cancelled");
    await expect(
      s.scheduling.cancelAppointment(receptionist, booked.id as string, null),
    ).rejects.toMatchObject({ statusCode: 409 });
  });
});

describe("walk-in and queue", () => {
  it("walk-in creates appointment and atomic tokens 1, 2 in one call", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    // Facility-local today 10:00/10:20 Asia/Dhaka (UTC+6), so the test
    // passes at any wall-clock time, including near midnight.
    const dhakaToday = new Date(Date.now() + 6 * 60 * 60_000).toISOString().slice(0, 10);
    const first = await s.scheduling.createWalkIn(receptionist, {
      startsAt: `${dhakaToday}T04:00:00.000Z`,
      patientId: s.patientIds[0],
      practitionerId: s.practitionerId,
      facilityId: FACILITY,
      durationMinutes: 15,
      reasonCategory: "consultation",
      priority: 0,
      checkInImmediately: true,
      capacityOverride: false,
    });
    const second = await s.scheduling.createWalkIn(receptionist, {
      patientId: s.patientIds[1],
      practitionerId: s.practitionerId,
      facilityId: FACILITY,
      startsAt: `${dhakaToday}T04:20:00.000Z`,
      durationMinutes: 15,
      reasonCategory: "consultation",
      priority: 0,
      checkInImmediately: true,
      capacityOverride: false,
    });
    expect((first.queueEntry as { tokenNumber: number }).tokenNumber).toBe(1);
    expect((second.queueEntry as { tokenNumber: number }).tokenNumber).toBe(2);
    expect((first.appointment as { status: string }).status).toBe("checked_in");
    const firstAppointmentId = (first.appointment as { id: string }).id;
    await expect(s.scheduling.checkIn(receptionist, firstAppointmentId)).rejects.toMatchObject({
      statusCode: 409,
    });
  });

  it("call-next honours priority, skip/recall/serving/complete flow works", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    const doctor = principal("doctor");
    const booked = [
      await s.scheduling.createAppointment(receptionist, bookInput(s, 0, "09:00")),
      await s.scheduling.createAppointment(receptionist, bookInput(s, 1, "09:30")),
      await s.scheduling.createAppointment(receptionist, bookInput(s, 2, "10:00", { priority: 5 })),
    ];
    const entries: Array<Record<string, unknown>> = [];
    let queueId = "";
    for (const appointment of booked) {
      const checked = await s.scheduling.checkIn(receptionist, appointment.id as string);
      queueId = checked.queueId as string;
      entries.push(checked.queueEntry as Record<string, unknown>);
    }
    expect(entries.map((e) => e.tokenNumber)).toEqual([1, 2, 3]);

    // Priority patient (token 3) is called first, then skipped.
    const calledFirst = await s.scheduling.callNext(receptionist, queueId);
    expect((calledFirst.queueEntry as { tokenNumber: number }).tokenNumber).toBe(3);
    await s.scheduling.skipEntry(receptionist, entries[2].id as string);

    // Waiting token 1 next; recall counts; serving blocks token 2.
    const calledSecond = await s.scheduling.callNext(receptionist, queueId);
    expect((calledSecond.queueEntry as { tokenNumber: number }).tokenNumber).toBe(1);
    const recalled = await s.scheduling.recallEntry(receptionist, entries[0].id as string);
    expect((recalled.queueEntry as { recallCount: number }).recallCount).toBe(1);
    const serving = await s.scheduling.servingEntry(doctor, entries[0].id as string);
    expect((serving.appointment as { status: string }).status).toBe("in_progress");
    await expect(s.scheduling.servingEntry(doctor, entries[1].id as string)).rejects.toMatchObject({
      statusCode: 409,
      details: { code: "already_serving" },
    });

    // Display is privacy-safe while token 1 is serving.
    const display = await s.scheduling.queueDisplay(receptionist, {
      facilityId: FACILITY,
      date: DATE,
    });
    const displayJson = JSON.stringify(display);
    expect(displayJson).not.toContain("Ayesha");
    expect(displayJson).not.toContain("8801712345600");
    const queues = display.queues as Array<{ nowServing: number; roomName: string }>;
    expect(queues[0].nowServing).toBe(1);
    expect(queues[0].roomName).toBe("Room 1");

    const completed = await s.scheduling.completeEntry(doctor, entries[0].id as string);
    expect((completed.appointment as { status: string }).status).toBe("completed");

    // Waiting token 2 before skipped token 3; skipped is not lost.
    const calledThird = await s.scheduling.callNext(receptionist, queueId);
    expect((calledThird.queueEntry as { tokenNumber: number }).tokenNumber).toBe(2);
    await s.scheduling.servingEntry(doctor, entries[1].id as string);
    await s.scheduling.completeEntry(doctor, entries[1].id as string);
    const calledFourth = await s.scheduling.callNext(receptionist, queueId);
    expect((calledFourth.queueEntry as { tokenNumber: number }).tokenNumber).toBe(3);
    await s.scheduling.servingEntry(doctor, entries[2].id as string);
    await s.scheduling.completeEntry(doctor, entries[2].id as string);
    await expect(s.scheduling.callNext(receptionist, queueId)).rejects.toMatchObject({
      statusCode: 409,
      details: { code: "queue_empty" },
    });
    const actions = await s.store.listAuditActions(ORG);
    for (const action of [
      "queue.checked_in",
      "queue.called",
      "queue.recalled",
      "queue.skipped",
      "queue.serving",
      "queue.completed",
    ]) {
      expect(actions).toContain(action);
    }
  });
});

describe("no-show, restricted fields, tenant isolation", () => {
  it("tracks no-show count and report", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    const booked = await s.scheduling.createAppointment(receptionist, bookInput(s, 0, "09:00"));
    const noShow = await s.scheduling.markNoShow(receptionist, booked.id as string, null);
    expect(noShow.status).toBe("no_show");
    expect(noShow.patientNoShowCount).toBe(1);
    const report = await s.scheduling.noShowReport(receptionist, {
      facilityId: FACILITY,
      from: DATE,
      to: DATE,
    });
    expect(report.total).toBe(1);
    expect(report.byPractitionerDay).toEqual([
      { practitionerId: s.practitionerId, date: DATE, count: 1 },
    ]);
  });

  it("hides reasonDetail from receptionist, shows to doctor; billing cannot book", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    const doctor = principal("doctor");
    const billing = principal("billing_officer");
    const booked = await s.scheduling.createAppointment(
      receptionist,
      bookInput(s, 0, "09:00", { reasonDetail: "chest pain since morning" }),
    );
    expect(booked.reasonDetail).toBeNull();
    const doctorView = await s.scheduling.getAppointment(doctor, booked.id as string);
    expect(doctorView.reasonDetail).toBe("chest pain since morning");
    await expect(
      s.scheduling.createAppointment(billing, bookInput(s, 1, "09:30")),
    ).rejects.toMatchObject({ statusCode: 403 });
  });

  it("cross-tenant appointment is invisible", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    const booked = await s.scheduling.createAppointment(receptionist, bookInput(s, 0, "09:00"));
    const other = principal("receptionist", OTHER_ORG);
    await expect(s.scheduling.getAppointment(other, booked.id as string)).rejects.toMatchObject({
      statusCode: 404,
    });
    const list = await s.scheduling.listAppointments(other, {
      page: 1,
      pageSize: 50,
    } as never);
    expect(list.total).toBe(0);
  });
});

describe("websocket queue synchronisation", () => {
  function fakeSocket(): QueueSocket & { sent: string[] } {
    const sent: string[] = [];
    return {
      readyState: 1,
      sent,
      send: (data: string) => sent.push(data),
      close: () => undefined,
      on: () => undefined,
    } as QueueSocket & { sent: string[] };
  }

  it("publishes staff and privacy-safe display payloads to subscribers only", async () => {
    const s = await setup();
    const receptionist = principal("receptionist");
    const published: QueueEvent[] = [];
    s.events.subscribe((event) => published.push(event));

    const auth = {
      resolvePrincipal: async () => receptionist,
    } as unknown as AuthService;
    const gateway = new QueueGateway(auth, s.store, s.events);
    const staffSocket = fakeSocket();
    const displaySocket = fakeSocket();
    await gateway.handleMessage(
      staffSocket,
      receptionist,
      JSON.stringify({ type: "subscribe", facilityId: FACILITY, audience: "staff" }),
    );
    await gateway.handleMessage(
      displaySocket,
      receptionist,
      JSON.stringify({ type: "subscribe", facilityId: FACILITY, audience: "display" }),
    );
    // Billing has no queue permission: subscription refused.
    const billingSocket = fakeSocket();
    await gateway.handleMessage(
      billingSocket,
      principal("billing_officer"),
      JSON.stringify({ type: "subscribe", facilityId: FACILITY, audience: "staff" }),
    );
    expect(billingSocket.sent.join(" ")).toContain("missing queue permission");

    const booked = await s.scheduling.createAppointment(receptionist, bookInput(s, 0, "09:00"));
    await s.scheduling.checkIn(receptionist, booked.id as string);

    expect(published).toHaveLength(1);
    expect(published[0].action).toBe("checked_in");
    expect(JSON.stringify(published[0].display)).not.toContain("Ayesha");
    expect(JSON.stringify(published[0].staff)).toContain("Ayesha Rahman");

    const staffEvents = staffSocket.sent.filter((m) => m.includes("queue.updated"));
    const displayEvents = displaySocket.sent.filter((m) => m.includes("queue.updated"));
    expect(staffEvents).toHaveLength(1);
    expect(displayEvents).toHaveLength(1);
    expect(displayEvents[0]).not.toContain("Ayesha");
    expect(displayEvents[0]).toContain('"tokenNumber":1');
    expect(billingSocket.sent.filter((m) => m.includes("queue.updated"))).toHaveLength(0);

    // Another organization's event never reaches these sockets.
    gateway.broadcast({ ...published[0], organizationId: OTHER_ORG });
    expect(staffSocket.sent.filter((m) => m.includes("queue.updated"))).toHaveLength(1);
  });
});

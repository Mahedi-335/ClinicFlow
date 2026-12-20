import { randomUUID } from "node:crypto";
import {
  DEFAULT_REMINDER_OFFSETS_MINUTES,
  type AppointmentCreateInput,
  type AppointmentListQuery,
  type AppointmentRescheduleInput,
  type AppointmentSlotsQuery,
  type NoShowReportQuery,
  type WalkInCreateInput,
} from "@clinicflow/shared";
import { principalHasPermission, type Principal, type RequestMeta } from "../auth/auth.service";
import {
  ClinicError,
  computeDaySessions,
  minutesOf,
  timeOf,
  type DaySession,
} from "./clinic.service";
import type { QueueEvent, QueueEvents } from "./queue-events";
import {
  ClinicStoreConflict,
  type AppointmentRecord,
  type AppointmentStatus,
  type ClinicStore,
  type FacilityRef,
  type PatientRecord,
  type PractitionerRecord,
  type QueueEntryRecord,
  type QueueRecord,
} from "./store";
import { addDays, utcToZonedParts, zonedTimeToUtc } from "./timezone";

/**
 * Phase 5: appointments + live queue.
 *
 * Rules locked here:
 * - Lifecycle requested -> confirmed -> checked_in -> in_progress ->
 *   completed, plus cancelled / no_show. Invalid moves are 409 and
 *   every move writes status history + audit.
 * - Booking validates practitioner assignment, published
 *   availability (leave/holiday aware) and session/day capacity.
 *   Overrides need appointments.manage for the facility and are
 *   audited. Overlap is rejected in the store/DB (GiST exclusion).
 * - Check-in creates the practitioner-day queue if needed and
 *   allocates an atomic token. Skip parks the entry as `skipped`;
 *   call-next serves waiting entries first (priority, then token),
 *   then skipped entries, so a skipped patient is never lost.
 * - Waiting-room display data never contains patient identity.
 * - Reminders are scheduled notification rows only; sending is
 *   Phase 7. Nothing is sent from this service.
 */

export const APPOINTMENT_TRANSITIONS: Record<AppointmentStatus, AppointmentStatus[]> = {
  requested: ["confirmed", "cancelled"],
  confirmed: ["checked_in", "cancelled", "no_show"],
  checked_in: ["in_progress", "cancelled", "no_show"],
  in_progress: ["completed"],
  completed: [],
  cancelled: [],
  no_show: [],
};

export function canTransition(from: AppointmentStatus, to: AppointmentStatus): boolean {
  return APPOINTMENT_TRANSITIONS[from].includes(to);
}

/** Waiting order: higher priority first, then lower token. */
export function compareQueueEntries(a: QueueEntryRecord, b: QueueEntryRecord): number {
  return b.priority - a.priority || a.tokenNumber - b.tokenNumber;
}

const ACTIVE_STATUSES: AppointmentStatus[] = [
  "requested",
  "confirmed",
  "checked_in",
  "in_progress",
];

interface BookingContext {
  facility: FacilityRef;
  practitioner: PractitionerRecord;
  localDate: string;
  session: DaySession | null;
  overrideUsed: boolean;
}

export class SchedulingService {
  constructor(
    private readonly store: ClinicStore,
    private readonly events: QueueEvents,
  ) {}

  private requirePermission(
    principal: Principal,
    permission: "appointments.manage" | "queue.manage",
    facilityId?: string | null,
  ): void {
    if (!principalHasPermission(principal, permission, facilityId)) {
      throw new ClinicError(403, `missing permission: ${permission}`);
    }
  }

  private canSeeClinical(principal: Principal): boolean {
    return principalHasPermission(principal, "encounters.read");
  }

  private publicAppointment(
    principal: Principal,
    appointment: AppointmentRecord,
    patient?: PatientRecord | null,
    practitioner?: PractitionerRecord | null,
    patientNoShowCount?: number,
  ): Record<string, unknown> {
    return {
      id: appointment.id,
      organizationId: appointment.organizationId,
      facilityId: appointment.facilityId,
      patientId: appointment.patientId,
      patientName: patient?.fullName ?? null,
      patientNumber: patient?.patientNumber ?? null,
      patientNoShowCount: patientNoShowCount ?? null,
      practitionerId: appointment.practitionerId,
      practitionerName: practitioner?.fullName ?? null,
      departmentId: appointment.departmentId,
      roomId: appointment.roomId,
      status: appointment.status,
      startsAt: appointment.startsAt.toISOString(),
      endsAt: appointment.endsAt.toISOString(),
      reasonCategory: appointment.reasonCategory,
      // Restricted clinical detail: receptionist/billing never see it.
      reasonDetail: this.canSeeClinical(principal) ? appointment.reasonDetail : null,
      source: appointment.source,
      priority: appointment.priority,
      version: appointment.version,
      createdAt: appointment.createdAt,
      updatedAt: appointment.updatedAt,
    };
  }

  private publicEntry(
    entry: QueueEntryRecord,
    patient?: PatientRecord | null,
  ): Record<string, unknown> {
    return {
      id: entry.id,
      queueId: entry.queueId,
      facilityId: entry.facilityId,
      appointmentId: entry.appointmentId,
      patientId: entry.patientId,
      patientName: patient?.fullName ?? null,
      patientNumber: patient?.patientNumber ?? null,
      tokenNumber: entry.tokenNumber,
      serviceDate: entry.serviceDate,
      status: entry.status,
      priority: entry.priority,
      checkedInAt: entry.checkedInAt,
      calledAt: entry.calledAt,
      recallCount: entry.recallCount,
      servingAt: entry.servingAt,
      skippedAt: entry.skippedAt,
      completedAt: entry.completedAt,
      version: entry.version,
    };
  }

  private async audit(
    tx: ClinicStore,
    principal: Principal,
    input: {
      facilityId?: string | null;
      action: string;
      entityType: string;
      entityId: string;
      after?: Record<string, unknown>;
    },
    meta: RequestMeta,
  ): Promise<void> {
    await tx.audit({
      organizationId: principal.organizationId,
      facilityId: input.facilityId ?? null,
      actorUserId: principal.userId,
      action: input.action,
      entityType: input.entityType,
      entityId: input.entityId,
      after: input.after,
      ipAddress: meta.ipAddress,
      userAgent: meta.userAgent,
    });
  }

  private async history(
    tx: ClinicStore,
    principal: Principal,
    appointment: AppointmentRecord,
    fromStatus: AppointmentStatus | null,
    toStatus: AppointmentStatus,
    note?: string | null,
    metadata?: Record<string, unknown> | null,
  ): Promise<void> {
    await tx.createAppointmentHistory({
      id: randomUUID(),
      organizationId: principal.organizationId,
      appointmentId: appointment.id,
      fromStatus,
      toStatus,
      changedByUserId: principal.userId,
      note: note ?? null,
      metadata: metadata ?? null,
      createdAt: new Date(),
    });
  }

  private assertTransition(appointment: AppointmentRecord, to: AppointmentStatus): void {
    if (!canTransition(appointment.status, to)) {
      throw new ClinicError(409, `appointment cannot move from ${appointment.status} to ${to}`, {
        code: "invalid_transition",
        from: appointment.status,
        to,
      });
    }
  }

  /** Build the staff + privacy-safe display payloads for an event. */
  private async queueEvent(
    tx: ClinicStore,
    principal: Principal,
    action: QueueEvent["action"],
    queue: QueueRecord,
    entry: QueueEntryRecord,
  ): Promise<QueueEvent> {
    const [patient, practitioner, room] = await Promise.all([
      tx.findPatient(principal.organizationId, entry.patientId),
      queue.practitionerId
        ? tx.findPractitioner(principal.organizationId, queue.practitionerId)
        : Promise.resolve(null),
      queue.roomId ? tx.findRoom(principal.organizationId, queue.roomId) : Promise.resolve(null),
    ]);
    const practitionerName = practitioner
      ? `${practitioner.title ? `${practitioner.title} ` : ""}${practitioner.fullName}`
      : null;
    return {
      type: "queue.updated",
      action,
      organizationId: principal.organizationId,
      facilityId: queue.facilityId,
      queueId: queue.id,
      at: new Date().toISOString(),
      staff: {
        entry: this.publicEntry(entry, patient),
        practitionerName,
        roomName: room?.name ?? null,
        serviceDate: queue.serviceDate,
      },
      // Privacy-safe: token + status + practitioner + room only.
      display: {
        tokenNumber: entry.tokenNumber,
        status: entry.status,
        practitionerName,
        roomName: room?.name ?? null,
        serviceDate: queue.serviceDate,
      },
    };
  }

  /** Run a tenant transaction, then publish its queue event (if any)
   *  only after the transaction commits. */
  private async run<T>(
    principal: Principal,
    work: (tx: ClinicStore, publish: (event: QueueEvent) => void) => Promise<T>,
  ): Promise<T> {
    const pending: QueueEvent[] = [];
    const result = await this.store.withTenant(principal.organizationId, (tx) =>
      work(tx, (event) => pending.push(event)),
    );
    for (const event of pending) this.events.publish(event);
    return result;
  }

  /* ---------------- availability / booking validation ---------------- */

  private async daySessions(
    tx: ClinicStore,
    principal: Principal,
    practitionerId: string,
    facility: FacilityRef,
    date: string,
    excludeAppointmentId?: string,
  ): Promise<DaySession[]> {
    const [weekly, exceptions, rules, appointments] = await Promise.all([
      tx.listAvailability(principal.organizationId, practitionerId, facility.id),
      tx.listExceptions(principal.organizationId, practitionerId),
      tx.listCapacityRules(principal.organizationId, practitionerId),
      tx.listAppointments({
        organizationId: principal.organizationId,
        practitionerId,
        facilityId: facility.id,
        fromUtc: zonedTimeToUtc(date, "00:00", facility.timezone),
        toUtc: zonedTimeToUtc(addDays(date, 1), "00:00", facility.timezone),
      }),
    ]);
    const booked = appointments.filter(
      (a) => a.id !== excludeAppointmentId && !["cancelled", "no_show"].includes(a.status),
    );
    const rule =
      rules.find(
        (r) =>
          r.facilityId === facility.id &&
          (!r.effectiveFrom || r.effectiveFrom <= date) &&
          (!r.effectiveTo || r.effectiveTo >= date),
      ) ??
      rules.find(
        (r) =>
          r.facilityId === null &&
          (!r.effectiveFrom || r.effectiveFrom <= date) &&
          (!r.effectiveTo || r.effectiveTo >= date),
      ) ??
      null;
    return computeDaySessions({
      date,
      facilityId: facility.id,
      weekly,
      exceptions,
      capacityRule: rule,
      bookedThatDay: booked.filter(
        (a) => utcToZonedParts(a.startsAt, facility.timezone).date === date,
      ).length,
      bookedInWindow: (startsAt, endsAt) =>
        booked.filter((a) => {
          const local = utcToZonedParts(a.startsAt, facility.timezone);
          return local.date === date && local.time >= startsAt && local.time < endsAt;
        }).length,
    });
  }

  private async validateBooking(
    tx: ClinicStore,
    principal: Principal,
    input: {
      practitionerId: string;
      facilityId: string;
      startsAt: Date;
      endsAt: Date;
      availabilityOverride: boolean;
      capacityOverride: boolean;
      excludeAppointmentId?: string;
    },
  ): Promise<BookingContext> {
    const facility = await tx.findFacility(principal.organizationId, input.facilityId);
    if (!facility) throw new ClinicError(400, "facility not found");
    const practitioner = await tx.findPractitioner(principal.organizationId, input.practitionerId);
    if (!practitioner) throw new ClinicError(404, "practitioner not found");
    if (practitioner.status !== "active") {
      throw new ClinicError(409, "practitioner is not active");
    }
    const assignments = await tx.listAssignments(principal.organizationId, input.practitionerId);
    if (!assignments.some((a) => a.facilityId === input.facilityId)) {
      throw new ClinicError(400, "practitioner is not assigned to this facility", {
        code: "practitioner_not_assigned",
      });
    }
    const startLocal = utcToZonedParts(input.startsAt, facility.timezone);
    const endLocal = utcToZonedParts(input.endsAt, facility.timezone);
    if (endLocal.date !== startLocal.date) {
      throw new ClinicError(400, "appointment must start and end on the same facility-local day");
    }
    const sessions = await this.daySessions(
      tx,
      principal,
      input.practitionerId,
      facility,
      startLocal.date,
      input.excludeAppointmentId,
    );
    const session =
      sessions.find(
        (s) => startLocal.time >= s.startsAt && endLocal.time <= s.endsAt && s.slots.length > 0,
      ) ?? null;
    let overrideUsed = false;
    if (!session) {
      const blocked = sessions.find((s) => s.blockedBy)?.blockedBy;
      if (!input.availabilityOverride) {
        throw new ClinicError(
          409,
          blocked
            ? `practitioner is unavailable (${blocked}) at this time`
            : "appointment is outside practitioner availability",
          { code: blocked ? "practitioner_unavailable" : "outside_availability" },
        );
      }
      overrideUsed = true;
    } else if (session.capacityRemaining <= 0 && !input.capacityOverride) {
      throw new ClinicError(409, "session capacity is full", { code: "capacity_full" });
    } else if (session.capacityRemaining <= 0 && input.capacityOverride) {
      overrideUsed = true;
    }
    return { facility, practitioner, localDate: startLocal.date, session, overrideUsed };
  }

  private async validateDepartmentRoom(
    tx: ClinicStore,
    principal: Principal,
    facilityId: string,
    departmentId?: string | null,
    roomId?: string | null,
  ): Promise<void> {
    if (departmentId) {
      const ok = await tx.departmentInFacility(principal.organizationId, facilityId, departmentId);
      if (!ok) throw new ClinicError(400, "department does not belong to this facility");
    }
    if (roomId) {
      const ok = await tx.roomInFacility(
        principal.organizationId,
        facilityId,
        roomId,
        departmentId ?? null,
      );
      if (!ok) throw new ClinicError(400, "room does not belong to this facility");
    }
  }

  /* ---------------- reminders ---------------- */

  private async scheduleReminders(
    tx: ClinicStore,
    principal: Principal,
    appointment: AppointmentRecord,
    patient: PatientRecord,
    practitioner: PractitionerRecord,
    facility: FacilityRef,
    offsets: readonly number[],
  ): Promise<number> {
    const channel = patient.phone ? "sms" : patient.email ? "email" : "in_app";
    const local = utcToZonedParts(appointment.startsAt, facility.timezone);
    let scheduled = 0;
    for (const offset of offsets) {
      const scheduledAt = new Date(appointment.startsAt.getTime() - offset * 60_000);
      if (scheduledAt.getTime() <= Date.now()) continue;
      const created = await tx.createReminder({
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: appointment.facilityId,
        patientId: patient.id,
        appointmentId: appointment.id,
        channel,
        status: "scheduled",
        templateCode: "appointment_reminder",
        title: "Appointment reminder",
        // No clinical detail in reminder text, ever.
        body: `Reminder: appointment with ${practitioner.fullName} on ${local.date} at ${local.time} (${facility.timezone}).`,
        scheduledAt,
        dedupeKey: `appt:${appointment.id}:reminder:${offset}:${appointment.startsAt.toISOString()}`,
        createdAt: new Date(),
        updatedAt: new Date(),
      });
      if (created) scheduled++;
    }
    return scheduled;
  }

  /* ---------------- slots ---------------- */

  async availableSlots(
    principal: Principal,
    query: AppointmentSlotsQuery,
  ): Promise<Record<string, unknown>> {
    this.requirePermission(principal, "appointments.manage", query.facilityId);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const facility = await tx.findFacility(principal.organizationId, query.facilityId);
      if (!facility) throw new ClinicError(404, "facility not found");
      const practitioner = await tx.findPractitioner(
        principal.organizationId,
        query.practitionerId,
      );
      if (!practitioner) throw new ClinicError(404, "practitioner not found");
      const assignments = await tx.listAssignments(principal.organizationId, query.practitionerId);
      if (!assignments.some((a) => a.facilityId === query.facilityId)) {
        throw new ClinicError(400, "practitioner is not assigned to this facility", {
          code: "practitioner_not_assigned",
        });
      }
      const appointments = await tx.listAppointments({
        organizationId: principal.organizationId,
        practitionerId: query.practitionerId,
        facilityId: query.facilityId,
        fromUtc: zonedTimeToUtc(query.from, "00:00", facility.timezone),
        toUtc: zonedTimeToUtc(addDays(query.to, 1), "00:00", facility.timezone),
      });
      const active = appointments.filter((a) => ACTIVE_STATUSES.includes(a.status));
      const days: Array<Record<string, unknown>> = [];
      for (
        let cursor = Date.parse(`${query.from}T00:00:00Z`);
        cursor <= Date.parse(`${query.to}T00:00:00Z`);
        cursor += 86_400_000
      ) {
        const date = new Date(cursor).toISOString().slice(0, 10);
        const sessions = await this.daySessions(
          tx,
          principal,
          query.practitionerId,
          facility,
          date,
        );
        days.push({
          date,
          sessions: sessions.map((session) => ({
            startsAt: session.startsAt,
            endsAt: session.endsAt,
            slotMinutes: session.slotMinutes,
            capacity: session.capacity,
            booked: session.booked,
            capacityRemaining: session.capacityRemaining,
            blockedBy: session.blockedBy,
            slots: session.slots.map((localStart) => {
              const startsAtUtc = zonedTimeToUtc(date, localStart, facility.timezone);
              const endsAtUtc = new Date(startsAtUtc.getTime() + session.slotMinutes * 60_000);
              const booked = active.some((a) => a.startsAt < endsAtUtc && startsAtUtc < a.endsAt);
              return {
                localDate: date,
                localStart,
                localEnd: timeOf(minutesOf(localStart) + session.slotMinutes),
                startsAt: startsAtUtc.toISOString(),
                endsAt: endsAtUtc.toISOString(),
                booked,
                available: !booked && session.capacityRemaining > 0,
              };
            }),
          })),
        });
      }
      return {
        practitionerId: query.practitionerId,
        facilityId: query.facilityId,
        timezone: facility.timezone,
        from: query.from,
        to: query.to,
        days,
      };
    });
  }

  /* ---------------- create / walk-in ---------------- */

  async createAppointment(
    principal: Principal,
    input: AppointmentCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    this.requirePermission(principal, "appointments.manage", input.facilityId);
    try {
      return await this.run(principal, async (tx) => {
        if (input.idempotencyKey) {
          const existing = await tx.findAppointmentByIdempotencyKey(
            principal.organizationId,
            input.idempotencyKey,
          );
          if (existing) {
            const [patient, practitioner] = await Promise.all([
              tx.findPatient(principal.organizationId, existing.patientId),
              tx.findPractitioner(principal.organizationId, existing.practitionerId),
            ]);
            return {
              ...this.publicAppointment(principal, existing, patient, practitioner),
              idempotentReplay: true,
            };
          }
        }
        const patient = await tx.findPatient(principal.organizationId, input.patientId);
        if (!patient) throw new ClinicError(404, "patient not found");
        await this.validateDepartmentRoom(
          tx,
          principal,
          input.facilityId,
          input.departmentId,
          input.roomId,
        );
        const startsAt = new Date(input.startsAt);
        const endsAt = new Date(input.endsAt);
        const context = await this.validateBooking(tx, principal, {
          practitionerId: input.practitionerId,
          facilityId: input.facilityId,
          startsAt,
          endsAt,
          availabilityOverride: input.availabilityOverride,
          capacityOverride: input.capacityOverride,
        });
        const appointment: AppointmentRecord = {
          id: randomUUID(),
          organizationId: principal.organizationId,
          facilityId: input.facilityId,
          patientId: input.patientId,
          practitionerId: input.practitionerId,
          departmentId: input.departmentId ?? null,
          roomId: input.roomId ?? null,
          status: input.status,
          startsAt,
          endsAt,
          reasonCategory: input.reasonCategory,
          reasonDetail: input.reasonDetail ?? null,
          source: input.source,
          priority: input.priority,
          idempotencyKey: input.idempotencyKey ?? null,
          createdByUserId: principal.userId,
          version: 1,
          createdAt: new Date(),
          updatedAt: new Date(),
        };
        await tx.createAppointment(appointment);
        await this.history(tx, principal, appointment, null, appointment.status);
        let remindersScheduled = 0;
        if (appointment.status === "confirmed") {
          remindersScheduled = await this.scheduleReminders(
            tx,
            principal,
            appointment,
            patient,
            context.practitioner,
            context.facility,
            input.reminderOffsetsMinutes ?? DEFAULT_REMINDER_OFFSETS_MINUTES,
          );
        }
        await this.audit(
          tx,
          principal,
          {
            facilityId: input.facilityId,
            action: "appointment.created",
            entityType: "appointment",
            entityId: appointment.id,
            after: {
              status: appointment.status,
              source: appointment.source,
              startsAt: appointment.startsAt.toISOString(),
              availabilityOverride: input.availabilityOverride,
              capacityOverride: input.capacityOverride,
              overrideUsed: context.overrideUsed,
              remindersScheduled,
            },
          },
          meta,
        );
        const noShowCount = await tx.countPatientNoShows(principal.organizationId, patient.id);
        return {
          ...this.publicAppointment(
            principal,
            appointment,
            patient,
            context.practitioner,
            noShowCount,
          ),
          remindersScheduled,
        };
      });
    } catch (error) {
      return this.replayOnIdempotencyConflict(principal, input.idempotencyKey, error);
    }
  }

  private async replayOnIdempotencyConflict(
    principal: Principal,
    idempotencyKey: string | undefined,
    error: unknown,
  ): Promise<Record<string, unknown>> {
    if (error instanceof ClinicStoreConflict) {
      if (idempotencyKey && error.message.includes("idempotency")) {
        const existing = await this.store.withTenant(principal.organizationId, (tx) =>
          tx.findAppointmentByIdempotencyKey(principal.organizationId, idempotencyKey),
        );
        if (existing) {
          return {
            ...this.publicAppointment(principal, existing),
            idempotentReplay: true,
          };
        }
      }
      throw new ClinicError(409, error.message, { code: "appointment_conflict" });
    }
    throw error;
  }

  async createWalkIn(
    principal: Principal,
    input: WalkInCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    this.requirePermission(principal, "appointments.manage", input.facilityId);
    if (input.checkInImmediately) {
      this.requirePermission(principal, "queue.manage", input.facilityId);
    }
    try {
      return await this.run(principal, async (tx, publish) => {
        if (input.idempotencyKey) {
          const existing = await tx.findAppointmentByIdempotencyKey(
            principal.organizationId,
            input.idempotencyKey,
          );
          if (existing) {
            return {
              appointment: this.publicAppointment(principal, existing),
              idempotentReplay: true,
            };
          }
        }
        const patient = await tx.findPatient(principal.organizationId, input.patientId);
        if (!patient) throw new ClinicError(404, "patient not found");
        await this.validateDepartmentRoom(
          tx,
          principal,
          input.facilityId,
          input.departmentId,
          input.roomId,
        );
        const facility = await tx.findFacility(principal.organizationId, input.facilityId);
        if (!facility) throw new ClinicError(400, "facility not found");
        const startsAt = input.startsAt ? new Date(input.startsAt) : new Date();
        const todayLocal = utcToZonedParts(new Date(), facility.timezone).date;
        if (utcToZonedParts(startsAt, facility.timezone).date !== todayLocal) {
          throw new ClinicError(400, "walk-in appointment must be facility-local today");
        }
        // Late-night walk-in: cap the end at facility-local day end so a
        // 23:50 arrival with a 15-minute duration is not rejected for
        // crossing midnight.
        const dayEnd = new Date(
          zonedTimeToUtc(todayLocal, "23:59", facility.timezone).getTime() + 59_000,
        );
        const requestedEnd = new Date(startsAt.getTime() + input.durationMinutes * 60_000);
        const endsAt = requestedEnd > dayEnd && dayEnd > startsAt ? dayEnd : requestedEnd;
        // Walk-ins may arrive outside published sessions (doctor is
        // present), but session capacity still applies.
        const context = await this.validateBooking(tx, principal, {
          practitionerId: input.practitionerId,
          facilityId: input.facilityId,
          startsAt,
          endsAt,
          availabilityOverride: true,
          capacityOverride: input.capacityOverride,
        });
        const appointment: AppointmentRecord = {
          id: randomUUID(),
          organizationId: principal.organizationId,
          facilityId: input.facilityId,
          patientId: input.patientId,
          practitionerId: input.practitionerId,
          departmentId: input.departmentId ?? null,
          roomId: input.roomId ?? null,
          status: "confirmed",
          startsAt,
          endsAt,
          reasonCategory: input.reasonCategory,
          reasonDetail: input.reasonDetail ?? null,
          source: "walk_in",
          priority: input.priority,
          idempotencyKey: input.idempotencyKey ?? null,
          createdByUserId: principal.userId,
          version: 1,
          createdAt: new Date(),
          updatedAt: new Date(),
        };
        await tx.createAppointment(appointment);
        await this.history(tx, principal, appointment, null, "confirmed", "walk-in");
        await this.audit(
          tx,
          principal,
          {
            facilityId: input.facilityId,
            action: "appointment.walk_in_created",
            entityType: "appointment",
            entityId: appointment.id,
            after: { startsAt: startsAt.toISOString(), overrideUsed: context.overrideUsed },
          },
          meta,
        );
        let queueEntry: Record<string, unknown> | null = null;
        let current = appointment;
        if (input.checkInImmediately) {
          const checked = await this.checkInTx(tx, principal, appointment, meta);
          current = checked.appointment;
          queueEntry = this.publicEntry(checked.entry, patient);
          publish(await this.queueEvent(tx, principal, "checked_in", checked.queue, checked.entry));
        }
        return {
          appointment: this.publicAppointment(principal, current, patient, context.practitioner),
          queueEntry,
        };
      });
    } catch (error) {
      if (error instanceof ClinicStoreConflict && input.idempotencyKey) {
        const replay = await this.replayOnIdempotencyConflict(
          principal,
          input.idempotencyKey,
          error,
        );
        return { appointment: replay, idempotentReplay: true };
      }
      if (error instanceof ClinicStoreConflict) {
        throw new ClinicError(409, error.message, { code: "appointment_conflict" });
      }
      throw error;
    }
  }

  /* ---------------- read / list ---------------- */

  async getAppointment(
    principal: Principal,
    appointmentId: string,
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const appointment = await tx.findAppointment(principal.organizationId, appointmentId);
      if (!appointment) throw new ClinicError(404, "appointment not found");
      this.requirePermission(principal, "appointments.manage", appointment.facilityId);
      const [patient, practitioner, history, reminders, noShowCount, entry] = await Promise.all([
        tx.findPatient(principal.organizationId, appointment.patientId),
        tx.findPractitioner(principal.organizationId, appointment.practitionerId),
        tx.listAppointmentHistory(principal.organizationId, appointmentId),
        tx.listReminders(principal.organizationId, appointmentId),
        tx.countPatientNoShows(principal.organizationId, appointment.patientId),
        tx.findActiveEntryForAppointment(principal.organizationId, appointmentId),
      ]);
      return {
        ...this.publicAppointment(principal, appointment, patient, practitioner, noShowCount),
        history: history.map((h) => ({
          fromStatus: h.fromStatus,
          toStatus: h.toStatus,
          note: h.note,
          metadata: h.metadata,
          createdAt: h.createdAt,
        })),
        reminders: reminders.map((r) => ({
          id: r.id,
          channel: r.channel,
          status: r.status,
          scheduledAt: r.scheduledAt,
        })),
        queueEntry: entry ? this.publicEntry(entry, patient) : null,
      };
    });
  }

  async listAppointments(
    principal: Principal,
    query: AppointmentListQuery,
  ): Promise<Record<string, unknown>> {
    this.requirePermission(principal, "appointments.manage", query.facilityId ?? null);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      let fromUtc = query.from ? new Date(query.from) : undefined;
      let toUtc = query.to ? new Date(query.to) : undefined;
      if (query.date) {
        const timezone = query.facilityId
          ? ((await tx.findFacility(principal.organizationId, query.facilityId))?.timezone ?? "UTC")
          : "UTC";
        fromUtc = zonedTimeToUtc(query.date, "00:00", timezone);
        toUtc = zonedTimeToUtc(addDays(query.date, 1), "00:00", timezone);
      }
      const appointments = await tx.listAppointments({
        organizationId: principal.organizationId,
        facilityId: query.facilityId,
        practitionerId: query.practitionerId,
        patientId: query.patientId,
        status: query.status,
        fromUtc,
        toUtc,
      });
      const total = appointments.length;
      const pageItems = appointments.slice(
        (query.page - 1) * query.pageSize,
        query.page * query.pageSize,
      );
      const patients = new Map<string, PatientRecord | null>();
      const practitioners = new Map<string, PractitionerRecord | null>();
      const items: Array<Record<string, unknown>> = [];
      for (const appointment of pageItems) {
        if (!patients.has(appointment.patientId)) {
          patients.set(
            appointment.patientId,
            await tx.findPatient(principal.organizationId, appointment.patientId),
          );
        }
        if (!practitioners.has(appointment.practitionerId)) {
          practitioners.set(
            appointment.practitionerId,
            await tx.findPractitioner(principal.organizationId, appointment.practitionerId),
          );
        }
        items.push(
          this.publicAppointment(
            principal,
            appointment,
            patients.get(appointment.patientId),
            practitioners.get(appointment.practitionerId),
          ),
        );
      }
      return { items, total, page: query.page, pageSize: query.pageSize };
    });
  }

  /* ---------------- lifecycle ---------------- */

  private async loadAppointment(
    tx: ClinicStore,
    principal: Principal,
    appointmentId: string,
  ): Promise<AppointmentRecord> {
    const appointment = await tx.findAppointment(principal.organizationId, appointmentId);
    if (!appointment) throw new ClinicError(404, "appointment not found");
    this.requirePermission(principal, "appointments.manage", appointment.facilityId);
    return appointment;
  }

  async confirmAppointment(
    principal: Principal,
    appointmentId: string,
    meta: RequestMeta = {},
    reminderOffsetsMinutes?: readonly number[],
  ): Promise<Record<string, unknown>> {
    return this.run(principal, async (tx) => {
      const appointment = await this.loadAppointment(tx, principal, appointmentId);
      this.assertTransition(appointment, "confirmed");
      const fromStatus = appointment.status;
      const updated = await tx.updateAppointment(principal.organizationId, appointmentId, {
        status: "confirmed",
      });
      if (!updated) throw new ClinicError(404, "appointment not found");
      await this.history(tx, principal, updated, fromStatus, "confirmed");
      const [patient, practitioner, facility] = await Promise.all([
        tx.findPatient(principal.organizationId, updated.patientId),
        tx.findPractitioner(principal.organizationId, updated.practitionerId),
        tx.findFacility(principal.organizationId, updated.facilityId),
      ]);
      let remindersScheduled = 0;
      if (patient && practitioner && facility) {
        remindersScheduled = await this.scheduleReminders(
          tx,
          principal,
          updated,
          patient,
          practitioner,
          facility,
          reminderOffsetsMinutes ?? DEFAULT_REMINDER_OFFSETS_MINUTES,
        );
      }
      await this.audit(
        tx,
        principal,
        {
          facilityId: updated.facilityId,
          action: "appointment.confirmed",
          entityType: "appointment",
          entityId: updated.id,
          after: {
            remindersScheduled,
            reminderOffsetsMinutes: [
              ...(reminderOffsetsMinutes ?? DEFAULT_REMINDER_OFFSETS_MINUTES),
            ],
          },
        },
        meta,
      );
      return {
        ...this.publicAppointment(principal, updated, patient, practitioner),
        remindersScheduled,
      };
    });
  }

  async rescheduleAppointment(
    principal: Principal,
    appointmentId: string,
    input: AppointmentRescheduleInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    try {
      return await this.run(principal, async (tx) => {
        const appointment = await this.loadAppointment(tx, principal, appointmentId);
        if (!["requested", "confirmed"].includes(appointment.status)) {
          throw new ClinicError(409, `cannot reschedule a ${appointment.status} appointment`, {
            code: "invalid_transition",
            from: appointment.status,
          });
        }
        const startsAt = new Date(input.startsAt);
        const endsAt = new Date(input.endsAt);
        const context = await this.validateBooking(tx, principal, {
          practitionerId: appointment.practitionerId,
          facilityId: appointment.facilityId,
          startsAt,
          endsAt,
          availabilityOverride: input.availabilityOverride,
          capacityOverride: input.capacityOverride,
          excludeAppointmentId: appointment.id,
        });
        const oldStartsAt = appointment.startsAt;
        const oldEndsAt = appointment.endsAt;
        const fromStatus = appointment.status;
        const updated = await tx.updateAppointment(principal.organizationId, appointmentId, {
          startsAt,
          endsAt,
        });
        if (!updated) throw new ClinicError(404, "appointment not found");
        await this.history(
          tx,
          principal,
          updated,
          fromStatus,
          fromStatus,
          input.reason ?? "rescheduled",
          {
            rescheduled: true,
            oldStartsAt: oldStartsAt.toISOString(),
            oldEndsAt: oldEndsAt.toISOString(),
            newStartsAt: startsAt.toISOString(),
            newEndsAt: endsAt.toISOString(),
          },
        );
        const patient = await tx.findPatient(principal.organizationId, updated.patientId);
        let remindersScheduled = 0;
        if (updated.status === "confirmed" && patient) {
          await tx.cancelScheduledReminders(principal.organizationId, updated.id);
          remindersScheduled = await this.scheduleReminders(
            tx,
            principal,
            updated,
            patient,
            context.practitioner,
            context.facility,
            input.reminderOffsetsMinutes ?? DEFAULT_REMINDER_OFFSETS_MINUTES,
          );
        }
        await this.audit(
          tx,
          principal,
          {
            facilityId: updated.facilityId,
            action: "appointment.rescheduled",
            entityType: "appointment",
            entityId: updated.id,
            after: {
              oldStartsAt: oldStartsAt.toISOString(),
              newStartsAt: startsAt.toISOString(),
              overrideUsed: context.overrideUsed,
              remindersScheduled,
            },
          },
          meta,
        );
        return {
          ...this.publicAppointment(principal, updated, patient, context.practitioner),
          remindersScheduled,
        };
      });
    } catch (error) {
      if (error instanceof ClinicStoreConflict) {
        throw new ClinicError(409, error.message, { code: "appointment_conflict" });
      }
      throw error;
    }
  }

  /** Shared cancel/no-show path: queue entry + reminders cleaned up. */
  private async endAppointment(
    principal: Principal,
    appointmentId: string,
    to: "cancelled" | "no_show",
    reason: string | null,
    meta: RequestMeta,
  ): Promise<Record<string, unknown>> {
    return this.run(principal, async (tx, publish) => {
      const appointment = await this.loadAppointment(tx, principal, appointmentId);
      this.assertTransition(appointment, to);
      const entry = await tx.findActiveEntryForAppointment(principal.organizationId, appointmentId);
      let cancelledEntry: QueueEntryRecord | null = null;
      if (entry) {
        cancelledEntry = await tx.updateQueueEntry(principal.organizationId, entry.id, {
          status: "cancelled",
          completedAt: new Date(),
        });
      }
      const fromStatus = appointment.status;
      const updated = await tx.updateAppointment(principal.organizationId, appointmentId, {
        status: to,
      });
      if (!updated) throw new ClinicError(404, "appointment not found");
      await this.history(tx, principal, updated, fromStatus, to, reason, {
        reason,
      });
      const remindersCancelled = await tx.cancelScheduledReminders(
        principal.organizationId,
        appointmentId,
      );
      await this.audit(
        tx,
        principal,
        {
          facilityId: updated.facilityId,
          action: to === "cancelled" ? "appointment.cancelled" : "appointment.no_show",
          entityType: "appointment",
          entityId: updated.id,
          after: { reason, remindersCancelled, queueEntryCancelled: Boolean(cancelledEntry) },
        },
        meta,
      );
      if (cancelledEntry) {
        const queue = await tx.findQueueById(principal.organizationId, cancelledEntry.queueId);
        if (queue) {
          publish(await this.queueEvent(tx, principal, "cancelled", queue, cancelledEntry));
        }
      }
      const patient = await tx.findPatient(principal.organizationId, updated.patientId);
      const noShowCount = await tx.countPatientNoShows(principal.organizationId, updated.patientId);
      return {
        ...this.publicAppointment(principal, updated, patient, null, noShowCount),
        remindersCancelled,
      };
    });
  }

  cancelAppointment(
    principal: Principal,
    appointmentId: string,
    reason: string | null,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.endAppointment(principal, appointmentId, "cancelled", reason, meta);
  }

  markNoShow(
    principal: Principal,
    appointmentId: string,
    note: string | null,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.endAppointment(principal, appointmentId, "no_show", note, meta);
  }

  async noShowReport(
    principal: Principal,
    query: NoShowReportQuery,
  ): Promise<Record<string, unknown>> {
    this.requirePermission(principal, "appointments.manage", query.facilityId ?? null);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const timezone = query.facilityId
        ? ((await tx.findFacility(principal.organizationId, query.facilityId))?.timezone ?? "UTC")
        : "UTC";
      const appointments = await tx.listAppointments({
        organizationId: principal.organizationId,
        facilityId: query.facilityId,
        practitionerId: query.practitionerId,
        status: "no_show",
        fromUtc: zonedTimeToUtc(query.from, "00:00", timezone),
        toUtc: zonedTimeToUtc(addDays(query.to, 1), "00:00", timezone),
      });
      const groups = new Map<string, { practitionerId: string; date: string; count: number }>();
      for (const appointment of appointments) {
        const date = utcToZonedParts(appointment.startsAt, timezone).date;
        const key = `${appointment.practitionerId}:${date}`;
        const group = groups.get(key) ?? {
          practitionerId: appointment.practitionerId,
          date,
          count: 0,
        };
        group.count++;
        groups.set(key, group);
      }
      return {
        from: query.from,
        to: query.to,
        timezone,
        total: appointments.length,
        byPractitionerDay: [...groups.values()].sort((a, b) =>
          `${a.date}${a.practitionerId}`.localeCompare(`${b.date}${b.practitionerId}`),
        ),
      };
    });
  }

  /* ---------------- check-in + queue ---------------- */

  private async checkInTx(
    tx: ClinicStore,
    principal: Principal,
    appointment: AppointmentRecord,
    meta: RequestMeta,
  ): Promise<{ appointment: AppointmentRecord; queue: QueueRecord; entry: QueueEntryRecord }> {
    this.assertTransition(appointment, "checked_in");
    const existing = await tx.findActiveEntryForAppointment(
      principal.organizationId,
      appointment.id,
    );
    if (existing) {
      throw new ClinicError(409, "appointment is already checked in", {
        code: "already_checked_in",
        tokenNumber: existing.tokenNumber,
      });
    }
    const facility = await tx.findFacility(principal.organizationId, appointment.facilityId);
    if (!facility) throw new ClinicError(400, "facility not found");
    const serviceDate = utcToZonedParts(appointment.startsAt, facility.timezone).date;
    let queue = await tx.findQueue({
      organizationId: principal.organizationId,
      facilityId: appointment.facilityId,
      practitionerId: appointment.practitionerId,
      serviceDate,
    });
    if (!queue) {
      const assignments = await tx.listAssignments(
        principal.organizationId,
        appointment.practitionerId,
      );
      const assignment = assignments.find((a) => a.facilityId === appointment.facilityId);
      queue = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: appointment.facilityId,
        practitionerId: appointment.practitionerId,
        departmentId: appointment.departmentId ?? assignment?.departmentId ?? null,
        roomId: appointment.roomId ?? assignment?.roomId ?? null,
        serviceDate,
        status: "open",
        createdAt: new Date(),
        updatedAt: new Date(),
      };
      await tx.createQueue(queue);
    }
    const tokenNumber = await tx.allocateTokenNumber(principal.organizationId, queue.id);
    const entry: QueueEntryRecord = {
      id: randomUUID(),
      organizationId: principal.organizationId,
      facilityId: appointment.facilityId,
      queueId: queue.id,
      patientId: appointment.patientId,
      appointmentId: appointment.id,
      tokenNumber,
      serviceDate,
      status: "waiting",
      priority: appointment.priority,
      checkedInAt: new Date(),
      calledAt: null,
      recallCount: 0,
      servingAt: null,
      skippedAt: null,
      completedAt: null,
      version: 1,
      createdAt: new Date(),
      updatedAt: new Date(),
    };
    await tx.createQueueEntry(entry);
    const fromStatus = appointment.status;
    const updated = await tx.updateAppointment(principal.organizationId, appointment.id, {
      status: "checked_in",
    });
    if (!updated) throw new ClinicError(404, "appointment not found");
    await this.history(tx, principal, updated, fromStatus, "checked_in", null, {
      tokenNumber,
      queueId: queue.id,
    });
    await this.audit(
      tx,
      principal,
      {
        facilityId: appointment.facilityId,
        action: "queue.checked_in",
        entityType: "queue_entry",
        entityId: entry.id,
        after: { appointmentId: appointment.id, tokenNumber, queueId: queue.id },
      },
      meta,
    );
    return { appointment: updated, queue, entry };
  }

  async checkIn(
    principal: Principal,
    appointmentId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    try {
      return await this.run(principal, async (tx, publish) => {
        const appointment = await this.loadAppointment(tx, principal, appointmentId);
        this.requirePermission(principal, "queue.manage", appointment.facilityId);
        const checked = await this.checkInTx(tx, principal, appointment, meta);
        publish(await this.queueEvent(tx, principal, "checked_in", checked.queue, checked.entry));
        const patient = await tx.findPatient(principal.organizationId, checked.entry.patientId);
        return {
          appointment: this.publicAppointment(principal, checked.appointment, patient),
          queueId: checked.queue.id,
          queueEntry: this.publicEntry(checked.entry, patient),
        };
      });
    } catch (error) {
      if (error instanceof ClinicStoreConflict) {
        throw new ClinicError(409, error.message, { code: "queue_conflict" });
      }
      throw error;
    }
  }

  private async loadQueue(
    tx: ClinicStore,
    principal: Principal,
    queueId: string,
  ): Promise<QueueRecord> {
    const queue = await tx.findQueueById(principal.organizationId, queueId);
    if (!queue) throw new ClinicError(404, "queue not found");
    return queue;
  }

  private async loadEntry(
    tx: ClinicStore,
    principal: Principal,
    entryId: string,
  ): Promise<QueueEntryRecord> {
    const entry = await tx.findQueueEntry(principal.organizationId, entryId);
    if (!entry) throw new ClinicError(404, "queue entry not found");
    this.requirePermission(principal, "queue.manage", entry.facilityId);
    return entry;
  }

  async getQueue(principal: Principal, queueId: string): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const queue = await this.loadQueue(tx, principal, queueId);
      this.requirePermission(principal, "queue.manage", queue.facilityId);
      return this.staffQueueView(tx, principal, queue);
    });
  }

  async listQueues(
    principal: Principal,
    query: { facilityId: string; practitionerId?: string; date?: string },
  ): Promise<Record<string, unknown>> {
    this.requirePermission(principal, "queue.manage", query.facilityId);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const facility = await tx.findFacility(principal.organizationId, query.facilityId);
      if (!facility) throw new ClinicError(404, "facility not found");
      const date = query.date ?? utcToZonedParts(new Date(), facility.timezone).date;
      const queues = await tx.listQueues({
        organizationId: principal.organizationId,
        facilityId: query.facilityId,
        practitionerId: query.practitionerId,
        serviceDate: date,
      });
      const items: Array<Record<string, unknown>> = [];
      for (const queue of queues) items.push(await this.staffQueueView(tx, principal, queue));
      return { date, items };
    });
  }

  private async staffQueueView(
    tx: ClinicStore,
    principal: Principal,
    queue: QueueRecord,
  ): Promise<Record<string, unknown>> {
    const entries = await tx.listQueueEntries(principal.organizationId, queue.id);
    const practitioner = queue.practitionerId
      ? await tx.findPractitioner(principal.organizationId, queue.practitionerId)
      : null;
    const room = queue.roomId ? await tx.findRoom(principal.organizationId, queue.roomId) : null;
    const patients = new Map<string, PatientRecord | null>();
    const entryViews: Array<Record<string, unknown>> = [];
    for (const entry of entries) {
      if (!patients.has(entry.patientId)) {
        patients.set(
          entry.patientId,
          await tx.findPatient(principal.organizationId, entry.patientId),
        );
      }
      entryViews.push(this.publicEntry(entry, patients.get(entry.patientId)));
    }
    const counts: Record<string, number> = {};
    for (const entry of entries) counts[entry.status] = (counts[entry.status] ?? 0) + 1;
    return {
      id: queue.id,
      facilityId: queue.facilityId,
      practitionerId: queue.practitionerId,
      practitionerName: practitioner?.fullName ?? null,
      departmentId: queue.departmentId,
      roomId: queue.roomId,
      roomName: room?.name ?? null,
      serviceDate: queue.serviceDate,
      status: queue.status,
      counts,
      entries: entryViews,
    };
  }

  /** Privacy-safe waiting-room display: tokens/status only. */
  async queueDisplay(
    principal: Principal,
    query: { facilityId: string; practitionerId?: string; date?: string },
  ): Promise<Record<string, unknown>> {
    const allowed =
      principalHasPermission(principal, "queue.manage", query.facilityId) ||
      principalHasPermission(principal, "appointments.manage", query.facilityId);
    if (!allowed) throw new ClinicError(403, "missing permission: queue.manage");
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const facility = await tx.findFacility(principal.organizationId, query.facilityId);
      if (!facility) throw new ClinicError(404, "facility not found");
      const date = query.date ?? utcToZonedParts(new Date(), facility.timezone).date;
      const queues = await tx.listQueues({
        organizationId: principal.organizationId,
        facilityId: query.facilityId,
        practitionerId: query.practitionerId,
        serviceDate: date,
      });
      const items: Array<Record<string, unknown>> = [];
      for (const queue of queues) items.push(await this.displayQueueView(tx, principal, queue));
      return { date, facilityId: query.facilityId, queues: items };
    });
  }

  async queueDisplayById(principal: Principal, queueId: string): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const queue = await this.loadQueue(tx, principal, queueId);
      const allowed =
        principalHasPermission(principal, "queue.manage", queue.facilityId) ||
        principalHasPermission(principal, "appointments.manage", queue.facilityId);
      if (!allowed) throw new ClinicError(403, "missing permission: queue.manage");
      return this.displayQueueView(tx, principal, queue);
    });
  }

  private async displayQueueView(
    tx: ClinicStore,
    principal: Principal,
    queue: QueueRecord,
  ): Promise<Record<string, unknown>> {
    const entries = await tx.listQueueEntries(principal.organizationId, queue.id);
    const practitioner = queue.practitionerId
      ? await tx.findPractitioner(principal.organizationId, queue.practitionerId)
      : null;
    const room = queue.roomId ? await tx.findRoom(principal.organizationId, queue.roomId) : null;
    const visible = entries
      .filter((e) => ["waiting", "called", "serving", "skipped"].includes(e.status))
      .sort(compareQueueEntries);
    return {
      queueId: queue.id,
      practitionerName: practitioner
        ? `${practitioner.title ? `${practitioner.title} ` : ""}${practitioner.fullName}`
        : null,
      roomName: room?.name ?? null,
      serviceDate: queue.serviceDate,
      nowServing: visible.find((e) => e.status === "serving")?.tokenNumber ?? null,
      called: visible.filter((e) => e.status === "called").map((e) => e.tokenNumber),
      waiting: visible
        .filter((e) => e.status === "waiting" || e.status === "skipped")
        .map((e) => ({ tokenNumber: e.tokenNumber, status: e.status })),
    };
  }

  /* ---------------- queue operations ---------------- */

  private async entryOperation(
    principal: Principal,
    entryId: string,
    action: QueueEvent["action"],
    meta: RequestMeta,
    work: (
      tx: ClinicStore,
      entry: QueueEntryRecord,
    ) => Promise<{ entry: QueueEntryRecord; appointment?: AppointmentRecord | null }>,
  ): Promise<Record<string, unknown>> {
    return this.run(principal, async (tx, publish) => {
      const entry = await this.loadEntry(tx, principal, entryId);
      const result = await work(tx, entry);
      const queue = await this.loadQueue(tx, principal, result.entry.queueId);
      await this.audit(
        tx,
        principal,
        {
          facilityId: result.entry.facilityId,
          action: `queue.${action}`,
          entityType: "queue_entry",
          entityId: result.entry.id,
          after: {
            tokenNumber: result.entry.tokenNumber,
            status: result.entry.status,
            appointmentId: result.entry.appointmentId,
          },
        },
        meta,
      );
      publish(await this.queueEvent(tx, principal, action, queue, result.entry));
      const patient = await tx.findPatient(principal.organizationId, result.entry.patientId);
      return {
        queueEntry: this.publicEntry(result.entry, patient),
        appointment: result.appointment
          ? this.publicAppointment(principal, result.appointment, patient)
          : null,
      };
    });
  }

  async callNext(
    principal: Principal,
    queueId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.run(principal, async (tx, publish) => {
      const queue = await this.loadQueue(tx, principal, queueId);
      this.requirePermission(principal, "queue.manage", queue.facilityId);
      const entries = await tx.listQueueEntries(principal.organizationId, queueId);
      const waiting = entries.filter((e) => e.status === "waiting").sort(compareQueueEntries);
      const skipped = entries.filter((e) => e.status === "skipped").sort(compareQueueEntries);
      const next = waiting[0] ?? skipped[0];
      if (!next) {
        throw new ClinicError(409, "no patient is waiting in this queue", {
          code: "queue_empty",
        });
      }
      const updated = await tx.updateQueueEntry(principal.organizationId, next.id, {
        status: "called",
        calledAt: new Date(),
      });
      if (!updated) throw new ClinicError(404, "queue entry not found");
      await this.audit(
        tx,
        principal,
        {
          facilityId: queue.facilityId,
          action: "queue.called",
          entityType: "queue_entry",
          entityId: updated.id,
          after: { tokenNumber: updated.tokenNumber, appointmentId: updated.appointmentId },
        },
        meta,
      );
      publish(await this.queueEvent(tx, principal, "called", queue, updated));
      const patient = await tx.findPatient(principal.organizationId, updated.patientId);
      return { queueEntry: this.publicEntry(updated, patient) };
    });
  }

  recallEntry(
    principal: Principal,
    entryId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.entryOperation(principal, entryId, "recalled", meta, async (tx, entry) => {
      if (!["called", "skipped"].includes(entry.status)) {
        throw new ClinicError(409, `cannot recall a ${entry.status} queue entry`, {
          code: "invalid_queue_transition",
          from: entry.status,
        });
      }
      const updated = await tx.updateQueueEntry(principal.organizationId, entry.id, {
        status: "called",
        calledAt: new Date(),
        recallCount: entry.recallCount + 1,
      });
      if (!updated) throw new ClinicError(404, "queue entry not found");
      return { entry: updated };
    });
  }

  skipEntry(
    principal: Principal,
    entryId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.entryOperation(principal, entryId, "skipped", meta, async (tx, entry) => {
      if (!["waiting", "called"].includes(entry.status)) {
        throw new ClinicError(409, `cannot skip a ${entry.status} queue entry`, {
          code: "invalid_queue_transition",
          from: entry.status,
        });
      }
      const updated = await tx.updateQueueEntry(principal.organizationId, entry.id, {
        status: "skipped",
        skippedAt: new Date(),
      });
      if (!updated) throw new ClinicError(404, "queue entry not found");
      return { entry: updated };
    });
  }

  servingEntry(
    principal: Principal,
    entryId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.entryOperation(principal, entryId, "serving", meta, async (tx, entry) => {
      if (!["waiting", "called", "skipped"].includes(entry.status)) {
        throw new ClinicError(409, `cannot start serving a ${entry.status} queue entry`, {
          code: "invalid_queue_transition",
          from: entry.status,
        });
      }
      const siblings = await tx.listQueueEntries(principal.organizationId, entry.queueId);
      if (siblings.some((e) => e.id !== entry.id && e.status === "serving")) {
        throw new ClinicError(409, "another patient is already being served in this queue", {
          code: "already_serving",
        });
      }
      const updated = await tx.updateQueueEntry(principal.organizationId, entry.id, {
        status: "serving",
        servingAt: new Date(),
      });
      if (!updated) throw new ClinicError(404, "queue entry not found");
      let appointment: AppointmentRecord | null = null;
      if (entry.appointmentId) {
        const current = await tx.findAppointment(principal.organizationId, entry.appointmentId);
        if (current && current.status === "checked_in") {
          appointment = await tx.updateAppointment(principal.organizationId, current.id, {
            status: "in_progress",
          });
          if (appointment) {
            await this.history(tx, principal, appointment, "checked_in", "in_progress");
          }
        } else {
          appointment = current;
        }
      }
      return { entry: updated, appointment };
    });
  }

  completeEntry(
    principal: Principal,
    entryId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.entryOperation(principal, entryId, "completed", meta, async (tx, entry) => {
      if (entry.status !== "serving") {
        throw new ClinicError(409, `cannot complete a ${entry.status} queue entry`, {
          code: "invalid_queue_transition",
          from: entry.status,
        });
      }
      const updated = await tx.updateQueueEntry(principal.organizationId, entry.id, {
        status: "completed",
        completedAt: new Date(),
      });
      if (!updated) throw new ClinicError(404, "queue entry not found");
      let appointment: AppointmentRecord | null = null;
      if (entry.appointmentId) {
        const current = await tx.findAppointment(principal.organizationId, entry.appointmentId);
        if (current && current.status === "in_progress") {
          appointment = await tx.updateAppointment(principal.organizationId, current.id, {
            status: "completed",
          });
          if (appointment) {
            await this.history(tx, principal, appointment, "in_progress", "completed");
            await tx.cancelScheduledReminders(principal.organizationId, appointment.id);
          }
        } else {
          appointment = current;
        }
      }
      return { entry: updated, appointment };
    });
  }
}

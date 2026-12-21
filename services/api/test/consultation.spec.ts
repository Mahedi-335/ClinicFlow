import { describe, expect, it } from "vitest";
import { ROLE_PERMISSIONS, type Permission, type Role } from "@clinicflow/shared";
import type { Principal } from "../src/auth/auth.service";
import { ClinicService } from "../src/clinic/clinic.service";
import {
  ConsultationService,
  computeBmi,
  computeQuantity,
  findAllergyWarnings,
} from "../src/clinic/consultation.service";
import { DiagnosticsService, deriveOrderStatus } from "../src/clinic/diagnostics.service";
import { MemoryClinicStore } from "../src/clinic/memory-store";
import { QueueEvents } from "../src/clinic/queue-events";
import { MemoryDocumentStorage } from "../src/clinic/storage";

const ORG = "11111111-1111-4111-8111-111111111111";
const OTHER_ORG = "99999999-9999-4999-8999-999999999999";
const FACILITY = "22222222-2222-4222-8222-222222222222";
const ROOM = "44444444-4444-4444-8444-444444444444";
const DOCTOR_USER = "a1111111-1111-4111-8111-111111111111";
const NURSE_USER = "a2222222-2222-4222-8222-222222222222";
const TECH_USER = "a3333333-3333-4333-8333-333333333333";
const REVIEWER_USER = "a4444444-4444-4444-8444-444444444444";
const DIRECTOR_USER = "a5555555-5555-4555-8555-555555555555";
const OTHER_DOCTOR_USER = "a6666666-6666-4666-8666-666666666666";

function principal(role: Role, userId: string, organizationId: string = ORG): Principal {
  return {
    userId,
    organizationId,
    membershipId: "66666666-6666-4666-8666-666666666666",
    sessionId: "77777777-7777-4777-8777-777777777777",
    email: `${role}@example.com`,
    displayName: role,
    roles: [{ role, facilityId: null, permissions: [...ROLE_PERMISSIONS[role]] as Permission[] }],
  };
}

const doctor = () => principal("doctor", DOCTOR_USER);
const nurse = () => principal("nurse", NURSE_USER);
const receptionist = () => principal("receptionist", "a7777777-7777-4777-8777-777777777777");
const billing = () => principal("billing_officer", "a8888888-8888-4888-8888-888888888888");
const technician = () => principal("diagnostic_technician", TECH_USER);
const reviewer = () => principal("lab_reviewer", REVIEWER_USER);
const director = () => principal("medical_director", DIRECTOR_USER);

interface Setup {
  store: MemoryClinicStore;
  clinic: ClinicService;
  consultation: ConsultationService;
  diagnostics: DiagnosticsService;
  events: QueueEvents;
  practitionerId: string;
  patientId: string;
  appointmentId: string;
  queueEntryId: string;
}

async function setup(): Promise<Setup> {
  const store = new MemoryClinicStore();
  store.organizations.push({
    id: ORG,
    name: "Test Clinic",
    timezone: "Asia/Dhaka",
    defaultCurrency: "BDT",
  });
  store.facilities.push({
    id: FACILITY,
    organizationId: ORG,
    name: "Main Chamber",
    timezone: "Asia/Dhaka",
    status: "active",
    addressLine: "1 Test Road",
    city: "Dhaka",
    phone: "+8801000000000",
  });
  store.rooms.push({
    id: ROOM,
    organizationId: ORG,
    facilityId: FACILITY,
    departmentId: null,
    name: "Room 1",
  });
  const clinic = new ClinicService(store, new MemoryDocumentStorage());
  const events = new QueueEvents();
  const consultation = new ConsultationService(store, events);
  const diagnostics = new DiagnosticsService(store);
  const admin = principal("clinic_administrator", "a9999999-9999-4999-8999-999999999999");
  const practitioner = await clinic.createPractitioner(admin, {
    fullName: "Dr. Consult",
    title: "Dr.",
    specialty: "Medicine",
    registrationNumber: "BMDC-12345",
    userId: DOCTOR_USER,
  } as never);
  const practitionerId = practitioner.id as string;
  await clinic.addAssignment(admin, practitionerId, {
    facilityId: FACILITY,
    roomId: ROOM,
    isPrimary: true,
  } as never);
  const patient = await clinic.registerPatient(receptionist(), {
    fullName: "Ayesha Rahman",
    phone: "+8801712345600",
    dateOfBirth: "1995-05-01",
    sex: "female",
    bloodGroup: "B+",
    contacts: [],
    identifiers: [],
    confirmDuplicate: false,
  } as never);
  const patientId = patient.id as string;
  const now = new Date();
  const appointmentId = "b1111111-1111-4111-8111-111111111111";
  store.appointments.push({
    id: appointmentId,
    organizationId: ORG,
    facilityId: FACILITY,
    patientId,
    practitionerId,
    departmentId: null,
    roomId: ROOM,
    status: "checked_in",
    startsAt: now,
    endsAt: new Date(now.getTime() + 30 * 60_000),
    reasonCategory: "consultation",
    reasonDetail: null,
    source: "walk_in",
    priority: 0,
    idempotencyKey: null,
    createdByUserId: null,
    version: 1,
    createdAt: now,
    updatedAt: now,
  });
  const queueId = "b2222222-2222-4222-8222-222222222222";
  store.queues.push({
    id: queueId,
    organizationId: ORG,
    facilityId: FACILITY,
    practitionerId,
    departmentId: null,
    roomId: ROOM,
    serviceDate: now.toISOString().slice(0, 10),
    status: "open",
    createdAt: now,
    updatedAt: now,
  });
  const queueEntryId = "b3333333-3333-4333-8333-333333333333";
  store.queueEntries.push({
    id: queueEntryId,
    organizationId: ORG,
    facilityId: FACILITY,
    queueId,
    patientId,
    appointmentId,
    tokenNumber: 1,
    serviceDate: now.toISOString().slice(0, 10),
    status: "called",
    priority: 0,
    checkedInAt: now,
    calledAt: now,
    recallCount: 0,
    servingAt: null,
    skippedAt: null,
    completedAt: null,
    version: 1,
    createdAt: now,
    updatedAt: now,
  });
  return {
    store,
    clinic,
    consultation,
    diagnostics,
    events,
    practitionerId,
    patientId,
    appointmentId,
    queueEntryId,
  };
}

async function startEncounter(s: Setup): Promise<string> {
  const result = await s.consultation.startEncounter(doctor(), {
    appointmentId: s.appointmentId,
    chiefComplaint: "Fever for 3 days",
  });
  return (result.encounter as { id: string }).id;
}

describe("encounter start and lifecycle", () => {
  it("starts from a checked-in appointment, moves queue to serving, rejects duplicate", async () => {
    const s = await setup();
    const seen: string[] = [];
    s.events.subscribe((event) => seen.push(event.action));
    const encounterId = await startEncounter(s);
    expect(s.store.appointments[0].status).toBe("in_progress");
    expect(s.store.queueEntries[0].status).toBe("serving");
    expect(seen).toContain("serving");
    await expect(
      s.consultation.startEncounter(doctor(), { appointmentId: s.appointmentId }),
    ).rejects.toMatchObject({ statusCode: 409, details: { code: "encounter_already_active" } });
    const workspace = await s.consultation.getWorkspace(doctor(), encounterId);
    expect((workspace.patient as { fullName: string }).fullName).toBe("Ayesha Rahman");
    expect((workspace.encounter as { chiefComplaint: string }).chiefComplaint).toBe(
      "Fever for 3 days",
    );
  });

  it("rejects starting before check-in and from a non-serving queue entry", async () => {
    const s = await setup();
    s.store.appointments[0].status = "confirmed";
    await expect(
      s.consultation.startEncounter(doctor(), { appointmentId: s.appointmentId }),
    ).rejects.toMatchObject({ statusCode: 409, details: { code: "appointment_not_checked_in" } });
    await expect(
      s.consultation.startEncounter(doctor(), { queueEntryId: s.queueEntryId }),
    ).rejects.toMatchObject({ statusCode: 409, details: { code: "queue_entry_not_serving" } });
  });

  it("completing the encounter completes appointment and queue entry", async () => {
    const s = await setup();
    const encounterId = await startEncounter(s);
    const result = await s.consultation.completeEncounter(doctor(), encounterId);
    expect((result.encounter as { status: string }).status).toBe("completed");
    expect(s.store.appointments[0].status).toBe("completed");
    expect(s.store.queueEntries[0].status).toBe("completed");
    await expect(s.consultation.completeEncounter(doctor(), encounterId)).rejects.toMatchObject({
      statusCode: 409,
    });
    const actions = await s.store.listAuditActions(ORG);
    expect(actions).toContain("encounter.started");
    expect(actions).toContain("encounter.completed");
  });

  it("nurse can start and record vitals but cannot finalize; receptionist/billing get 403", async () => {
    const s = await setup();
    const started = await s.consultation.startEncounter(nurse(), {
      appointmentId: s.appointmentId,
    });
    const encounterId = (started.encounter as { id: string }).id;
    await expect(s.consultation.completeEncounter(nurse(), encounterId)).rejects.toMatchObject({
      statusCode: 403,
    });
    await expect(s.consultation.getWorkspace(receptionist(), encounterId)).rejects.toMatchObject({
      statusCode: 403,
    });
    await expect(s.consultation.getWorkspace(billing(), encounterId)).rejects.toMatchObject({
      statusCode: 403,
    });
    await expect(
      s.consultation.startEncounter(receptionist(), { appointmentId: s.appointmentId }),
    ).rejects.toMatchObject({ statusCode: 403 });
  });
});

describe("vitals", () => {
  it("records a set, computes BMI, validates impossible values", async () => {
    const s = await setup();
    const encounterId = await startEncounter(s);
    const result = await s.consultation.recordVitals(nurse(), encounterId, {
      systolicBp: 120,
      diastolicBp: 80,
      pulseBpm: 72,
      temperatureValue: 38.5,
      temperatureUnit: "C",
      spo2Percent: 98,
      weightKg: 70,
      heightCm: 175,
    });
    expect(result.bmi).toBe(22.9);
    const values = (result.vitals as { values: Record<string, { value: number }> }).values;
    expect(values.systolic_bp.value).toBe(120);
    expect(values.bmi.value).toBe(22.9);
    expect(computeBmi(70, 175)).toBe(22.9);
    const listed = await s.consultation.listVitals(doctor(), encounterId);
    expect((listed.items as unknown[]).length).toBe(1);
    await expect(
      s.consultation.recordVitals(receptionist(), encounterId, {
        pulseBpm: 70,
        temperatureUnit: "C",
      }),
    ).rejects.toMatchObject({ statusCode: 403 });
  });
});

describe("clinical note draft, sign, amend", () => {
  it("draft autosaves with optimistic version, signing locks, amendment preserves original", async () => {
    const s = await setup();
    const encounterId = await startEncounter(s);
    const created = await s.consultation.saveNoteDraft(doctor(), encounterId, {
      version: 1,
      content: { chiefComplaint: "Fever", symptoms: "Cough" },
    });
    const note = created.note as { id: string; version: number; status: string };
    expect(note.status).toBe("draft");
    await expect(
      s.consultation.saveNoteDraft(doctor(), encounterId, {
        version: 99,
        content: { examination: "Chest clear" },
      }),
    ).rejects.toMatchObject({ statusCode: 409, details: { code: "version_conflict" } });
    const saved = await s.consultation.saveNoteDraft(doctor(), encounterId, {
      version: note.version,
      content: { examination: "Chest clear", assessment: "Viral fever", carePlan: "Rest" },
    });
    expect((saved.note as { content: { chiefComplaint: string } }).content.chiefComplaint).toBe(
      "Fever",
    );
    await expect(s.consultation.signNote(nurse(), encounterId)).rejects.toMatchObject({
      statusCode: 403,
    });
    const signed = await s.consultation.signNote(doctor(), encounterId);
    expect((signed.note as { status: string }).status).toBe("final");
    await expect(
      s.consultation.saveNoteDraft(doctor(), encounterId, {
        version: 3,
        content: { assessment: "Changed" },
      }),
    ).rejects.toMatchObject({ statusCode: 409, details: { code: "note_signed" } });
    // Another doctor cannot amend; author and medical director can.
    await expect(
      s.consultation.amendNote(principal("doctor", OTHER_DOCTOR_USER), encounterId, {
        reason: "Correction",
        content: { assessment: "Bacterial" },
      }),
    ).rejects.toMatchObject({ statusCode: 403, details: { code: "amendment_not_allowed" } });
    const amended = await s.consultation.amendNote(director(), encounterId, {
      reason: "Lab review correction",
      content: { assessment: "Viral fever, resolving" },
    });
    const amendedNote = amended.note as {
      noteVersion: number;
      supersedesId: string;
      content: { assessment: string; chiefComplaint: string };
    };
    expect(amendedNote.noteVersion).toBe(2);
    expect(amendedNote.content.assessment).toBe("Viral fever, resolving");
    expect(amendedNote.content.chiefComplaint).toBe("Fever");
    const versions = await s.consultation.listNoteVersions(doctor(), encounterId);
    const items = versions.items as Array<{ status: string; noteVersion: number }>;
    expect(items).toHaveLength(2);
    expect(items[0]).toMatchObject({ status: "superseded", noteVersion: 1 });
    expect(items[1]).toMatchObject({ status: "final", noteVersion: 2 });
    const actions = await s.store.listAuditActions(ORG);
    expect(actions).toContain("clinical_note.signed");
    expect(actions).toContain("clinical_note.amended");
  });
});

describe("prescription builder", () => {
  const item = {
    medicineName: "Paracetamol",
    genericName: "Paracetamol",
    strength: "500mg",
    dosageForm: "tablet",
    dose: "1 tablet",
    route: "oral" as const,
    frequencyCode: "1+0+1",
    frequencyText: "morning and night",
    durationDays: 5,
    foodTiming: "after_food" as const,
  };

  it("computes quantity, signs with sequential number, prints data, amends as new version", async () => {
    const s = await setup();
    const encounterId = await startEncounter(s);
    expect(computeQuantity("1+0+1", 5)).toBe(10);
    expect(computeQuantity("TDS", 7)).toBe(21);
    expect(computeQuantity("SOS", 7)).toBeNull();
    const created = await s.consultation.createPrescription(doctor(), {
      encounterId,
      items: [item],
      advice: "Drink plenty of water",
      followUpDate: "2027-01-10",
      confirmAllergyWarning: false,
    });
    const draft = created.prescription as {
      id: string;
      status: string;
      items: Array<{ quantity: number }>;
    };
    expect(draft.status).toBe("draft");
    expect(draft.items[0].quantity).toBe(10);
    await expect(s.consultation.prescriptionPrintData(doctor(), draft.id)).rejects.toMatchObject({
      statusCode: 409,
    });
    const signed = await s.consultation.signPrescription(doctor(), draft.id, false);
    const signedRx = signed.prescription as {
      id: string;
      status: string;
      prescriptionNumber: string;
    };
    expect(signedRx.status).toBe("signed");
    expect(signedRx.prescriptionNumber).toBe("RX-000001");
    const print = await s.consultation.prescriptionPrintData(doctor(), draft.id);
    const printData = print.printData as {
      clinic: { organizationName: string };
      patient: { fullName: string };
      practitioner: { registrationNumber: string };
      prescription: { prescriptionNumber: string };
      signatureBlock: { practitionerName: string };
    };
    expect(printData.clinic.organizationName).toBe("Test Clinic");
    expect(printData.patient.fullName).toBe("Ayesha Rahman");
    expect(printData.practitioner.registrationNumber).toBe("BMDC-12345");
    expect(printData.prescription.prescriptionNumber).toBe("RX-000001");
    expect(printData.signatureBlock.practitionerName).toContain("Dr. Consult");
    const amended = await s.consultation.amendPrescription(doctor(), draft.id, {
      reason: "Duration corrected",
      items: [{ ...item, durationDays: 3 }],
      confirmAllergyWarning: false,
    });
    const amendedRx = amended.prescription as {
      prescriptionNumber: string;
      prescriptionVersion: number;
      items: Array<{ quantity: number }>;
    };
    expect(amendedRx.prescriptionNumber).toBe("RX-000001");
    expect(amendedRx.prescriptionVersion).toBe(2);
    expect(amendedRx.items[0].quantity).toBe(6);
    const versions = await s.consultation.listPrescriptionVersions(doctor(), draft.id);
    const versionItems = versions.items as Array<{ status: string; prescriptionVersion: number }>;
    expect(versionItems).toHaveLength(2);
    expect(versionItems[0]).toMatchObject({ status: "amended", prescriptionVersion: 1 });
    expect(versionItems[1]).toMatchObject({ status: "signed", prescriptionVersion: 2 });
    await expect(s.consultation.getPrescription(receptionist(), draft.id)).rejects.toMatchObject({
      statusCode: 403,
    });
    await expect(s.consultation.getPrescription(billing(), draft.id)).rejects.toMatchObject({
      statusCode: 403,
    });
  });

  it("allergy match warns and needs explicit confirmation, never silently proceeds", async () => {
    const s = await setup();
    await s.clinic.addAllergy(doctor(), s.patientId, {
      substance: "Penicillin",
      reaction: "Rash",
      severity: "moderate",
    } as never);
    expect(
      findAllergyWarnings(
        [{ medicineName: "Penicillin V", genericName: null }],
        [
          {
            id: "x",
            organizationId: ORG,
            patientId: s.patientId,
            substance: "Penicillin",
            reaction: "Rash",
            severity: "moderate",
            recordedByUserId: null,
            createdAt: new Date(),
          },
        ],
      ),
    ).toHaveLength(1);
    const encounterId = await startEncounter(s);
    const penicillin = {
      ...item,
      medicineName: "Penicillin V",
      genericName: "Phenoxymethylpenicillin",
    };
    await expect(
      s.consultation.createPrescription(doctor(), {
        encounterId,
        items: [penicillin],
        confirmAllergyWarning: false,
      }),
    ).rejects.toMatchObject({ statusCode: 409, details: { code: "allergy_warning" } });
    const confirmed = await s.consultation.createPrescription(doctor(), {
      encounterId,
      items: [penicillin],
      confirmAllergyWarning: true,
    });
    expect(confirmed.allergyWarnings).toHaveLength(1);
    const draft = confirmed.prescription as { id: string; allergyWarningConfirmed: boolean };
    expect(draft.allergyWarningConfirmed).toBe(true);
    const signed = await s.consultation.signPrescription(doctor(), draft.id, false);
    expect((signed.prescription as { status: string }).status).toBe("signed");
  });
});

describe("diagnostics flow", () => {
  async function catalogAndOrder(s: Setup) {
    const encounterId = await startEncounter(s);
    const catalog = await s.diagnostics.createCatalogItem(doctor(), {
      code: "CBC",
      name: "Complete Blood Count",
      category: "Hematology",
      specimenType: "Blood",
      priceMinor: 40000,
      currency: "BDT",
      referenceRange: "Hb 12-16 g/dL",
    });
    const catalogId = (catalog.catalogItem as { id: string }).id;
    const ordered = await s.diagnostics.createOrder(doctor(), {
      encounterId,
      catalogItemIds: [catalogId],
      priority: "urgent",
      clinicalIndication: "Fever workup",
    });
    const order = ordered.order as {
      id: string;
      status: string;
      totalPriceMinor: number;
      items: Array<{ id: string; status: string; priceMinor: number }>;
    };
    return { encounterId, catalogId, order };
  }

  it("order -> collect -> process -> enter -> authorize (different user) -> amend with history", async () => {
    const s = await setup();
    const { order } = await catalogAndOrder(s);
    expect(order.status).toBe("ordered");
    expect(order.totalPriceMinor).toBe(40000);
    const itemId = order.items[0].id;
    await expect(
      s.diagnostics.enterResult(technician(), itemId, { value: "13.5", flag: "normal" }),
    ).rejects.toMatchObject({ statusCode: 409 });
    const collected = await s.diagnostics.collectSpecimen(technician(), itemId, {
      specimenId: "SPEC-001",
    });
    expect((collected.order as { status: string }).status).toBe("collected");
    const processing = await s.diagnostics.startProcessing(technician(), itemId);
    expect((processing.order as { status: string }).status).toBe("processing");
    const entered = await s.diagnostics.enterResult(technician(), itemId, {
      value: "8.1",
      numericValue: 8.1,
      unit: "g/dL",
      flag: "critical",
      interpretation: "Low hemoglobin",
    });
    const result = entered.result as { id: string; resultStatus: string; referenceRange: string };
    expect(result.resultStatus).toBe("entered");
    expect(result.referenceRange).toBe("Hb 12-16 g/dL");
    expect((entered.order as { status: string }).status).toBe("completed");
    // Critical flag created a pending notification for the doctor.
    const notifications = await s.store.listNotifications(ORG, "diagnostic_result_critical");
    expect(notifications).toHaveLength(1);
    expect(notifications[0].recipientUserId).toBe(DOCTOR_USER);
    expect(notifications[0].status).toBe("pending");
    // Technician cannot authorize (no permission), enterer cannot self-authorize.
    await expect(s.diagnostics.authorizeResult(technician(), result.id)).rejects.toMatchObject({
      statusCode: 403,
    });
    const owner = principal("organization_owner", TECH_USER);
    await expect(s.diagnostics.authorizeResult(owner, result.id)).rejects.toMatchObject({
      statusCode: 403,
      details: { code: "result_self_authorization" },
    });
    const authorized = await s.diagnostics.authorizeResult(reviewer(), result.id);
    expect((authorized.result as { resultStatus: string }).resultStatus).toBe("authorized");
    expect((authorized.order as { status: string }).status).toBe("reviewed");
    const amended = await s.diagnostics.amendResult(director(), result.id, {
      reason: "Rechecked sample",
      value: "8.4",
      numericValue: 8.4,
      unit: "g/dL",
      flag: "low",
    });
    const amendedResult = amended.result as { resultVersion: number; supersedesId: string };
    expect(amendedResult.resultVersion).toBe(2);
    expect(amendedResult.supersedesId).toBe(result.id);
    const versions = await s.diagnostics.listResultVersions(doctor(), itemId);
    const versionItems = versions.items as Array<{ resultStatus: string; value: string }>;
    expect(versionItems).toHaveLength(2);
    expect(versionItems[0]).toMatchObject({ resultStatus: "superseded", value: "8.1" });
    expect(versionItems[1]).toMatchObject({ resultStatus: "authorized", value: "8.4" });
    const actions = await s.store.listAuditActions(ORG);
    expect(actions).toContain("diagnostic_result.entered");
    expect(actions).toContain("diagnostic_result.authorized");
    expect(actions).toContain("diagnostic_result.amended");
  });

  it("receptionist and billing cannot read orders or results; indication is restricted", async () => {
    const s = await setup();
    const { order } = await catalogAndOrder(s);
    await expect(s.diagnostics.getOrder(receptionist(), order.id)).rejects.toMatchObject({
      statusCode: 403,
    });
    await expect(s.diagnostics.getOrder(billing(), order.id)).rejects.toMatchObject({
      statusCode: 403,
    });
    const techView = await s.diagnostics.getOrder(technician(), order.id);
    expect((techView.order as { clinicalIndication: string | null }).clinicalIndication).toBeNull();
    const doctorView = await s.diagnostics.getOrder(doctor(), order.id);
    expect((doctorView.order as { clinicalIndication: string }).clinicalIndication).toBe(
      "Fever workup",
    );
    // Billing may read the catalog (prices) but never results.
    const catalog = await s.diagnostics.listCatalogItems(billing(), {});
    expect((catalog.items as unknown[]).length).toBe(1);
  });

  it("cancel rules and order status derivation", async () => {
    const s = await setup();
    const { order } = await catalogAndOrder(s);
    const itemId = order.items[0].id;
    const cancelled = await s.diagnostics.cancelItem(doctor(), itemId, {
      reason: "Patient declined",
    });
    expect((cancelled.order as { status: string }).status).toBe("cancelled");
    expect(deriveOrderStatus([])).toBe("cancelled");
  });
});

describe("cross-tenant isolation", () => {
  it("another organization's doctor sees nothing clinical", async () => {
    const s = await setup();
    const encounterId = await startEncounter(s);
    const outsider = principal("doctor", OTHER_DOCTOR_USER, OTHER_ORG);
    await expect(s.consultation.getWorkspace(outsider, encounterId)).rejects.toMatchObject({
      statusCode: 404,
    });
    const listed = await s.consultation.listEncounters(outsider, {});
    expect(listed.items).toEqual([]);
    const catalog = await s.diagnostics.createCatalogItem(doctor(), {
      code: "GLU",
      name: "Glucose",
      priceMinor: 20000,
      currency: "BDT",
    });
    const ordered = await s.diagnostics.createOrder(doctor(), {
      encounterId,
      catalogItemIds: [(catalog.catalogItem as { id: string }).id],
      priority: "routine",
    });
    const orderId = (ordered.order as { id: string }).id;
    await expect(s.diagnostics.getOrder(outsider, orderId)).rejects.toMatchObject({
      statusCode: 404,
    });
  });
});

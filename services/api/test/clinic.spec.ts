import { describe, expect, it } from "vitest";
import { ROLE_PERMISSIONS, type Permission, type Role } from "@clinicflow/shared";
import type { Principal } from "../src/auth/auth.service";
import {
  ClinicError,
  ClinicService,
  computeDaySessions,
  duplicateReasons,
  formatPatientNumber,
  generateSlotStarts,
} from "../src/clinic/clinic.service";
import { MemoryClinicStore } from "../src/clinic/memory-store";
import { MemoryDocumentStorage, verifyDownloadToken } from "../src/clinic/storage";
import type { AvailabilityRecord, ExceptionRecord } from "../src/clinic/store";

const ORG = "11111111-1111-4111-8111-111111111111";
const FACILITY = "22222222-2222-4222-8222-222222222222";
const DEPARTMENT = "33333333-3333-4333-8333-333333333333";
const ROOM = "44444444-4444-4444-8444-444444444444";

function principal(role: Role): Principal {
  return {
    userId: "55555555-5555-4555-8555-555555555555",
    organizationId: ORG,
    membershipId: "66666666-6666-4666-8666-666666666666",
    sessionId: "77777777-7777-4777-8777-777777777777",
    email: `${role}@example.com`,
    displayName: role,
    roles: [{ role, facilityId: null, permissions: [...ROLE_PERMISSIONS[role]] as Permission[] }],
  };
}

function setup(): {
  store: MemoryClinicStore;
  storage: MemoryDocumentStorage;
  clinic: ClinicService;
} {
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
  });
  const storage = new MemoryDocumentStorage();
  return { store, storage, clinic: new ClinicService(store, storage) };
}

const patientInput = {
  fullName: "Ayesha Rahman",
  dateOfBirth: "1995-04-12",
  sex: "female" as const,
  bloodGroup: "B+",
  phone: "+8801712345678",
  emergencyContactName: "Karim Rahman",
  emergencyContactPhone: "+8801812345678",
  contacts: [],
  identifiers: [{ identifierType: "nid", identifierValue: "1995123456" }],
  confirmDuplicate: false,
};

describe("patient numbers and duplicate logic", () => {
  it("formats sequential patient numbers", () => {
    expect(formatPatientNumber(1)).toBe("P-000001");
    expect(formatPatientNumber(123456)).toBe("P-123456");
  });

  it("explains duplicate matches by phone and name+dob", () => {
    const candidate = {
      id: "x",
      organizationId: ORG,
      patientNumber: "P-000001",
      fullName: "Ayesha Rahman",
      dateOfBirth: "1995-04-12",
      sex: null,
      bloodGroup: null,
      phone: "01712-345678",
      email: null,
      addressLine: null,
      city: null,
      emergencyContactName: null,
      emergencyContactPhone: null,
      version: 1,
      createdAt: new Date(),
      updatedAt: new Date(),
    };
    expect(
      duplicateReasons(
        { fullName: "ayesha rahman", dateOfBirth: "1995-04-12", phones: ["+8801712345678"] },
        candidate,
      ),
    ).toEqual(["same_name_and_date_of_birth"]);
    expect(
      duplicateReasons(
        { fullName: "Other", dateOfBirth: null, phones: ["01712345678"] },
        candidate,
      ),
    ).toEqual(["same_phone"]);
  });
});

describe("patients", () => {
  it("registers with sequential numbers and warns on duplicates without merging", async () => {
    const { clinic, store } = setup();
    const receptionist = principal("receptionist");
    const first = await clinic.registerPatient(receptionist, patientInput);
    expect(first.patientNumber).toBe("P-000001");

    await expect(clinic.registerPatient(receptionist, patientInput)).rejects.toMatchObject({
      statusCode: 409,
      details: { code: "duplicate_patient_warning" },
    });
    expect(store.patients).toHaveLength(1);

    const confirmed = await clinic.registerPatient(receptionist, {
      ...patientInput,
      identifiers: [],
      confirmDuplicate: true,
    });
    expect(confirmed.patientNumber).toBe("P-000002");
    expect(store.patients).toHaveLength(2);
    expect(await store.listAuditActions(ORG)).toContain("patient.created");
  });

  it("searches by name, phone, patient number and identifier", async () => {
    const { clinic } = setup();
    const receptionist = principal("receptionist");
    await clinic.registerPatient(receptionist, patientInput);
    for (const query of ["ayesha", "1712345", "P-000001", "1995123456"]) {
      const result = await clinic.searchPatients(receptionist, query, 1, 20);
      expect(result.total, query).toBe(1);
    }
    const none = await clinic.searchPatients(receptionist, "nobody", 1, 20);
    expect(none.total).toBe(0);
  });

  it("hides clinical fields from receptionist and billing, shows to doctor", async () => {
    const { clinic } = setup();
    const receptionist = principal("receptionist");
    const doctor = principal("doctor");
    const billing = principal("billing_officer");
    const patient = await clinic.registerPatient(receptionist, patientInput);
    const patientId = patient.id as string;
    await clinic.addAllergy(doctor, patientId, {
      substance: "Penicillin",
      reaction: "Rash",
      severity: "severe",
    });
    await clinic.addCondition(doctor, patientId, {
      name: "Hypertension",
      status: "chronic",
    });
    await clinic.addMedicalHistory(doctor, patientId, {
      category: "surgery",
      title: "Appendectomy",
      occurredOn: "2018-01-01",
    });

    for (const viewer of [receptionist, billing]) {
      const profile = await clinic.getPatientProfile(viewer, patientId);
      expect(profile.clinical).toBeNull();
      expect(profile.bloodGroup).toBeUndefined();
      expect(profile.emergencyContactName).toBe("Karim Rahman");
      await expect(clinic.getClinical(viewer, patientId)).rejects.toMatchObject({
        statusCode: 403,
      });
    }
    const doctorProfile = await clinic.getPatientProfile(doctor, patientId);
    expect(doctorProfile.bloodGroup).toBe("B+");
    const clinical = doctorProfile.clinical as {
      allergies: unknown[];
      conditions: unknown[];
      medicalHistory: unknown[];
    };
    expect(clinical.allergies).toHaveLength(1);
    expect(clinical.conditions).toHaveLength(1);
    expect(clinical.medicalHistory).toHaveLength(1);
  });

  it("enforces optimistic version on update", async () => {
    const { clinic } = setup();
    const receptionist = principal("receptionist");
    const patient = await clinic.registerPatient(receptionist, patientInput);
    const updated = await clinic.updatePatient(receptionist, patient.id as string, {
      phone: "+8801999999999",
      version: 1,
    });
    expect(updated.version).toBe(2);
    await expect(
      clinic.updatePatient(receptionist, patient.id as string, {
        phone: "+8801888888888",
        version: 1,
      }),
    ).rejects.toMatchObject({ statusCode: 409 });
  });

  it("uploads documents privately and issues signed download URLs with access logs", async () => {
    const { clinic, store, storage } = setup();
    const receptionist = principal("receptionist");
    const billing = principal("billing_officer");
    const patient = await clinic.registerPatient(receptionist, patientInput);
    const patientId = patient.id as string;
    const content = Buffer.from("%PDF-1.4 fake lab report");
    const document = await clinic.uploadDocument(receptionist, patientId, {
      documentType: "lab_report",
      title: "CBC report",
      fileName: "cbc.pdf",
      mimeType: "application/pdf",
      contentBase64: content.toString("base64"),
      facilityId: FACILITY,
    });
    expect(document.storageKey).toBeUndefined();
    expect(document.sizeBytes).toBe(content.length);

    await expect(clinic.listDocuments(billing, patientId)).rejects.toMatchObject({
      statusCode: 403,
    });
    const issued = await clinic.documentDownloadUrl(receptionist, patientId, document.id as string);
    const token = String(issued.url).split("/").pop()!;
    const payload = verifyDownloadToken(token);
    expect(payload?.documentId).toBe(document.id);
    expect(await storage.get(payload!.key)).toEqual(content);
    expect(await store.listDocumentAccessActions(ORG, document.id as string)).toContain(
      "download_url_issued",
    );
    expect(await store.listAuditActions(ORG)).toContain("patient.document_download_url_issued");
  });
});

describe("availability and capacity", () => {
  const weekly: AvailabilityRecord[] = [
    {
      id: "a1",
      organizationId: ORG,
      practitionerId: "p1",
      facilityId: FACILITY,
      dayOfWeek: 1, // Monday
      startsAt: "09:00",
      endsAt: "11:00",
      slotMinutes: 30,
      maxPatients: null,
      effectiveFrom: null,
      effectiveTo: null,
    },
  ];

  it("generates slots inside the session window", () => {
    expect(generateSlotStarts("09:00", "10:30", 30)).toEqual(["09:00", "09:30", "10:00"]);
    expect(generateSlotStarts("09:00", "09:20", 30)).toEqual([]);
  });

  it("removes leave slots and applies capacity rules", () => {
    const leave: ExceptionRecord = {
      id: "e1",
      organizationId: ORG,
      practitionerId: "p1",
      facilityId: null,
      kind: "leave",
      startsOn: "2026-12-21", // Monday
      endsOn: "2026-12-21",
      startsAt: "10:00",
      endsAt: "11:00",
      reason: "Personal",
    };
    const sessions = computeDaySessions({
      date: "2026-12-21",
      facilityId: FACILITY,
      weekly,
      exceptions: [leave],
      capacityRule: {
        id: "c1",
        organizationId: ORG,
        practitionerId: "p1",
        facilityId: null,
        maxPerSession: 3,
        maxPerDay: 2,
        effectiveFrom: null,
        effectiveTo: null,
      },
      bookedInWindow: () => 1,
      bookedThatDay: 1,
    });
    expect(sessions).toHaveLength(1);
    expect(sessions[0].slots).toEqual(["09:00", "09:30"]);
    expect(sessions[0].capacity).toBe(2);
    expect(sessions[0].capacityRemaining).toBe(1); // day cap 2 - booked 1
  });

  it("full-day holiday blocks every slot", () => {
    const sessions = computeDaySessions({
      date: "2026-12-21",
      facilityId: FACILITY,
      weekly,
      exceptions: [
        {
          id: "e2",
          organizationId: ORG,
          practitionerId: "p1",
          facilityId: FACILITY,
          kind: "holiday",
          startsOn: "2026-12-21",
          endsOn: "2026-12-21",
          startsAt: null,
          endsAt: null,
          reason: null,
        },
      ],
      capacityRule: null,
      bookedInWindow: () => 0,
      bookedThatDay: 0,
    });
    expect(sessions[0].slots).toEqual([]);
    expect(sessions[0].blockedBy).toBe("holiday");
    expect(sessions[0].capacityRemaining).toBe(0);
  });
});

describe("practitioners", () => {
  it("creates profile, credentials, assignment, availability, leave and capacity", async () => {
    const { clinic, store } = setup();
    const admin = principal("clinic_administrator");
    const receptionist = principal("receptionist");
    const practitioner = await clinic.createPractitioner(admin, {
      fullName: "Dr. Tanvir Hasan",
      title: "MBBS",
      specialty: "Medicine",
      registrationNumber: "BMDC-12345",
      consultationFeeMinor: 80000,
      consultationFeeCurrency: "BDT",
    });
    const practitionerId = practitioner.id as string;
    const credential = await clinic.addCredential(admin, practitionerId, {
      credentialType: "medical_registration",
      credentialNumber: "BMDC-12345",
      issuingAuthority: "BMDC",
      verified: true,
    });
    const updatedCredential = await clinic.updateCredential(
      admin,
      practitionerId,
      credential.id as string,
      {
        credentialType: "medical_registration",
        credentialNumber: "BMDC-12345",
        issuingAuthority: "BMDC",
        issuedOn: "2018-01-15",
        expiresOn: "2028-01-14",
        verified: true,
      },
    );
    expect(updatedCredential.expiresOn).toBe("2028-01-14");
    const degree = await clinic.addCredential(admin, practitionerId, {
      credentialType: "degree",
      credentialNumber: "MBBS-1",
      verified: false,
    });
    // Editing onto an existing type+number conflicts; unknown id 404s.
    await expect(
      clinic.updateCredential(admin, practitionerId, degree.id as string, {
        credentialType: "medical_registration",
        credentialNumber: "BMDC-12345",
        verified: false,
      }),
    ).rejects.toBeInstanceOf(ClinicError);
    await expect(
      clinic.updateCredential(admin, practitionerId, "missing", {
        credentialType: "degree",
        credentialNumber: "MBBS-2",
        verified: false,
      }),
    ).rejects.toBeInstanceOf(ClinicError);
    await clinic.deleteCredential(admin, practitionerId, degree.id as string);
    const detail = await clinic.getPractitioner(admin, practitionerId);
    expect(detail.credentials).toHaveLength(1);
    const assignment = await clinic.addAssignment(admin, practitionerId, {
      facilityId: FACILITY,
      departmentId: DEPARTMENT,
      roomId: ROOM,
      isPrimary: true,
    });
    expect(assignment.roomId).toBe(ROOM);
    await expect(
      clinic.addAssignment(admin, practitionerId, { facilityId: FACILITY, isPrimary: false }),
    ).rejects.toBeInstanceOf(ClinicError);

    // 2026-12-21 is a Monday.
    await clinic.addAvailability(admin, practitionerId, {
      facilityId: FACILITY,
      dayOfWeek: 1,
      startsAt: "09:00",
      endsAt: "12:00",
      slotMinutes: 20,
      maxPatients: 6,
    });
    await clinic.setCapacityRule(admin, practitionerId, {
      facilityId: FACILITY,
      maxPerSession: 5,
      maxPerDay: 5,
    });
    store.bookedAppointments.push(
      {
        organizationId: ORG,
        practitionerId,
        facilityId: FACILITY,
        serviceDate: "2026-12-21",
        startsAt: "09:00",
        status: "confirmed",
      },
      {
        organizationId: ORG,
        practitionerId,
        facilityId: FACILITY,
        serviceDate: "2026-12-21",
        startsAt: "09:20",
        status: "cancelled",
      },
    );
    const slots = await clinic.availabilitySlots(receptionist, practitionerId, {
      facilityId: FACILITY,
      from: "2026-12-21",
      to: "2026-12-21",
    });
    const days = slots.days as Array<{ sessions: Array<Record<string, unknown>> }>;
    expect(days[0].sessions[0].capacity).toBe(5);
    expect(days[0].sessions[0].booked).toBe(1);
    expect(days[0].sessions[0].capacityRemaining).toBe(4);

    await clinic.addException(admin, practitionerId, {
      kind: "leave",
      startsOn: "2026-12-21",
      endsOn: "2026-12-21",
      reason: "Conference",
    });
    const onLeave = await clinic.availabilitySlots(receptionist, practitionerId, {
      facilityId: FACILITY,
      from: "2026-12-21",
      to: "2026-12-21",
    });
    const leaveDays = onLeave.days as Array<{ sessions: Array<Record<string, unknown>> }>;
    expect(leaveDays[0].sessions[0].slots).toEqual([]);
    expect(leaveDays[0].sessions[0].blockedBy).toBe("leave");

    const actions = await store.listAuditActions(ORG);
    expect(actions).toContain("practitioner.created");
    expect(actions).toContain("practitioner.credential_updated");
    expect(actions).toContain("practitioner.credential_removed");
    expect(actions).toContain("practitioner.assigned");
    expect(actions).toContain("practitioner.availability_added");
    expect(actions).toContain("practitioner.exception_added");
    expect(actions).toContain("practitioner.capacity_rule_set");
  });

  it("rejects assignment to a department/room of another facility", async () => {
    const { clinic } = setup();
    const admin = principal("clinic_administrator");
    const practitioner = await clinic.createPractitioner(admin, {
      fullName: "Dr. Other",
    });
    await expect(
      clinic.addAssignment(admin, practitioner.id as string, {
        facilityId: FACILITY,
        departmentId: "99999999-9999-4999-8999-999999999999",
        isPrimary: false,
      }),
    ).rejects.toMatchObject({ statusCode: 400 });
  });
});

import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { ROLE_PERMISSIONS, type Permission, type Role } from "@clinicflow/shared";
import { AuthService, type Principal } from "../src/auth/auth.service";
import type { EmailProvider } from "../src/auth/email";
import { PgAuthStore, pgPoolAdapter } from "../src/auth/pg-store";
import { ClinicService } from "../src/clinic/clinic.service";
import { ConsultationService } from "../src/clinic/consultation.service";
import { DiagnosticsService } from "../src/clinic/diagnostics.service";
import { PgClinicStore } from "../src/clinic/pg-store";
import { QueueEvents } from "../src/clinic/queue-events";
import { SchedulingService } from "../src/clinic/scheduling.service";
import { MemoryDocumentStorage } from "../src/clinic/storage";

/**
 * Phase 6 integration test against a real migrated + seeded
 * PostgreSQL (migrations 0001-0006). Skips cleanly without
 * DATABASE_URL.
 */
const databaseUrl = process.env.DATABASE_URL;

describe.skipIf(!databaseUrl)("consultation, prescription, diagnostics (PostgreSQL)", () => {
  const pool = new pg.Pool({ connectionString: databaseUrl });
  const email: EmailProvider = {
    sendPasswordReset: async () => undefined,
    sendInvitation: async () => undefined,
  };
  const auth = new AuthService(new PgAuthStore(pgPoolAdapter(pool)), email);
  const clinicStore = new PgClinicStore(pgPoolAdapter(pool));
  const clinic = new ClinicService(clinicStore, new MemoryDocumentStorage());
  const events = new QueueEvents();
  const scheduling = new SchedulingService(clinicStore, events);
  const consultation = new ConsultationService(clinicStore, events);
  const diagnostics = new DiagnosticsService(clinicStore);
  const suffix = randomUUID().slice(0, 8);

  afterAll(async () => {
    await pool.end();
  });

  function asRole(owner: Principal, role: Role, userId: string = randomUUID()): Principal {
    return {
      ...owner,
      userId,
      roles: [{ role, facilityId: null, permissions: [...ROLE_PERMISSIONS[role]] as Permission[] }],
    };
  }

  it("book -> check-in -> encounter -> vitals -> note -> prescription -> diagnostics -> amend", async () => {
    const owner = await auth.registerOrganization({
      organizationName: "Phase Six Clinic",
      organizationSlug: `phase6-${suffix}`,
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Owner",
      ownerEmail: `owner6-${suffix}@example.com`,
      ownerPassword: "correct-horse-10",
      facility: { name: "Main", code: "MAIN", type: "multi_doctor_clinic" },
    });
    const { verifyAccessToken } = await import("../src/auth/crypto");
    const principal = await auth.resolvePrincipal(verifyAccessToken(owner.accessToken)!);
    expect(principal).not.toBeNull();
    const doctor = asRole(principal!, "doctor", principal!.userId);
    const receptionist = asRole(principal!, "receptionist");
    const nurse = asRole(principal!, "nurse");
    const technician = asRole(principal!, "diagnostic_technician");
    const reviewer = asRole(principal!, "lab_reviewer");
    const admin = asRole(principal!, "clinic_administrator");
    // Role principals need real user rows for audit foreign keys.
    for (const rolePrincipal of [receptionist, nurse, technician, reviewer, admin]) {
      await pool.query(
        "INSERT INTO users (id, email, display_name) VALUES ($1, $2, $3) ON CONFLICT (id) DO NOTHING",
        [
          rolePrincipal.userId,
          `${rolePrincipal.userId.slice(0, 8)}-${suffix}@example.com`,
          "Integration role user",
        ],
      );
    }
    const facilities = await new PgAuthStore(pgPoolAdapter(pool)).withTenant(
      owner.organization.id,
      (tx) => tx.listFacilities(owner.organization.id),
    );
    const facilityId = facilities[0].id;

    const practitioner = await clinic.createPractitioner(admin, {
      fullName: "Dr. Integration Six",
      title: "Dr.",
      specialty: "Medicine",
      registrationNumber: "BMDC-99999",
      userId: doctor.userId,
    } as never);
    const practitionerId = practitioner.id as string;
    await clinic.addAssignment(admin, practitionerId, { facilityId, isPrimary: true });
    await clinic.addAvailability(admin, practitionerId, {
      facilityId,
      dayOfWeek: 1,
      startsAt: "09:00",
      endsAt: "11:00",
      slotMinutes: 30,
      maxPatients: 4,
    });
    const patient = await clinic.registerPatient(receptionist, {
      fullName: "Integration Patient",
      phone: "+8801711111112",
      contacts: [],
      identifiers: [],
      confirmDuplicate: true,
    });
    const patientId = patient.id as string;

    const appointment = await scheduling.createAppointment(receptionist, {
      patientId,
      practitionerId,
      facilityId,
      startsAt: "2027-01-04T03:00:00.000Z",
      endsAt: "2027-01-04T03:30:00.000Z",
      source: "booked",
      reasonCategory: "consultation",
      status: "confirmed",
      priority: 0,
      availabilityOverride: false,
      capacityOverride: false,
    } as never);
    await scheduling.checkIn(receptionist, appointment.id as string);

    const started = await consultation.startEncounter(doctor, {
      appointmentId: appointment.id as string,
      chiefComplaint: "Fever",
    });
    const encounterId = (started.encounter as { id: string }).id;
    const vitals = await consultation.recordVitals(nurse, encounterId, {
      systolicBp: 118,
      diastolicBp: 76,
      weightKg: 65,
      heightCm: 170,
      temperatureUnit: "C",
    });
    expect(vitals.bmi).toBe(22.5);

    await consultation.saveNoteDraft(doctor, encounterId, {
      version: 1,
      content: { chiefComplaint: "Fever", assessment: "Viral fever", carePlan: "Rest" },
    });
    const signedNote = await consultation.signNote(doctor, encounterId);
    expect((signedNote.note as { status: string }).status).toBe("final");

    const draft = await consultation.createPrescription(doctor, {
      encounterId,
      items: [
        {
          medicineName: "Paracetamol",
          strength: "500mg",
          dosageForm: "tablet",
          dose: "1 tablet",
          route: "oral",
          frequencyCode: "1+0+1",
          durationDays: 5,
          foodTiming: "after_food",
        },
      ],
      advice: "Rest and fluids",
      confirmAllergyWarning: false,
    });
    const prescriptionId = (draft.prescription as { id: string }).id;
    const signed = await consultation.signPrescription(doctor, prescriptionId, false);
    expect((signed.prescription as { prescriptionNumber: string }).prescriptionNumber).toBe(
      "RX-000001",
    );
    const print = await consultation.prescriptionPrintData(doctor, prescriptionId);
    expect(
      (print.printData as { practitioner: { registrationNumber: string } }).practitioner
        .registrationNumber,
    ).toBe("BMDC-99999");

    const catalog = await diagnostics.createCatalogItem(doctor, {
      code: "CBC",
      name: "Complete Blood Count",
      specimenType: "Blood",
      priceMinor: 40000,
      currency: "BDT",
      referenceRange: "Hb 12-16 g/dL",
    });
    const ordered = await diagnostics.createOrder(doctor, {
      encounterId,
      catalogItemIds: [(catalog.catalogItem as { id: string }).id],
      priority: "routine",
      clinicalIndication: "Fever workup",
    });
    const order = ordered.order as { id: string; items: Array<{ id: string }> };
    const itemId = order.items[0].id;
    await diagnostics.collectSpecimen(technician, itemId, { specimenId: "SPEC-6" });
    await diagnostics.startProcessing(technician, itemId);
    const entered = await diagnostics.enterResult(technician, itemId, {
      value: "8.0",
      numericValue: 8.0,
      unit: "g/dL",
      flag: "critical",
    });
    const resultId = (entered.result as { id: string }).id;
    const notifications = await clinicStore.withTenant(owner.organization.id, (tx) =>
      tx.listNotifications(owner.organization.id, "diagnostic_result_critical"),
    );
    expect(notifications).toHaveLength(1);
    expect(notifications[0].recipientUserId).toBe(doctor.userId);
    const authorized = await diagnostics.authorizeResult(reviewer, resultId);
    expect((authorized.order as { status: string }).status).toBe("reviewed");
    const amended = await diagnostics.amendResult(reviewer, resultId, {
      reason: "Rechecked",
      value: "8.3",
      numericValue: 8.3,
      unit: "g/dL",
      flag: "low",
    });
    expect((amended.result as { resultVersion: number }).resultVersion).toBe(2);

    const completed = await consultation.completeEncounter(doctor, encounterId);
    expect((completed.encounter as { status: string }).status).toBe("completed");

    const actions = await clinicStore.withTenant(owner.organization.id, (tx) =>
      tx.listAuditActions(owner.organization.id),
    );
    for (const action of [
      "encounter.started",
      "encounter.vitals_recorded",
      "clinical_note.signed",
      "prescription.signed",
      "diagnostic_order.created",
      "diagnostic_result.entered",
      "diagnostic_result.authorized",
      "diagnostic_result.amended",
      "encounter.completed",
    ]) {
      expect(actions).toContain(action);
    }

    // Cross-tenant invisibility.
    const other = await auth.registerOrganization({
      organizationName: "Other Six Clinic",
      organizationSlug: `phase6-other-${suffix}`,
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Other Owner",
      ownerEmail: `other6-${suffix}@example.com`,
      ownerPassword: "correct-horse-10",
    });
    const otherPrincipal = await auth.resolvePrincipal(verifyAccessToken(other.accessToken)!);
    await expect(
      consultation.getWorkspace(asRole(otherPrincipal!, "doctor"), encounterId),
    ).rejects.toMatchObject({ statusCode: 404 });
    await expect(
      diagnostics.getOrder(asRole(otherPrincipal!, "doctor"), order.id),
    ).rejects.toMatchObject({ statusCode: 404 });
  });
});

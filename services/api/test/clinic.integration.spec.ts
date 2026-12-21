import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { ROLE_PERMISSIONS, type Permission, type Role } from "@clinicflow/shared";
import { AuthService, type Principal } from "../src/auth/auth.service";
import type { EmailProvider } from "../src/auth/email";
import { PgAuthStore, pgPoolAdapter } from "../src/auth/pg-store";
import { ClinicService } from "../src/clinic/clinic.service";
import { PgClinicStore } from "../src/clinic/pg-store";
import { MemoryDocumentStorage } from "../src/clinic/storage";

/**
 * Phase 4 integration test against a real migrated + seeded
 * PostgreSQL (migrations 0001-0004). Skips cleanly without
 * DATABASE_URL.
 */
const databaseUrl = process.env.DATABASE_URL;

describe.skipIf(!databaseUrl)("patients and practitioners (PostgreSQL)", () => {
  const pool = new pg.Pool({ connectionString: databaseUrl });
  const email: EmailProvider = {
    sendPasswordReset: async () => undefined,
    sendInvitation: async () => undefined,
  };
  const auth = new AuthService(new PgAuthStore(pgPoolAdapter(pool)), email);
  const clinicStore = new PgClinicStore(pgPoolAdapter(pool));
  const clinic = new ClinicService(clinicStore, new MemoryDocumentStorage());
  const suffix = randomUUID().slice(0, 8);

  afterAll(async () => {
    await pool.end();
  });

  function asRole(owner: Principal, role: Role): Principal {
    return {
      ...owner,
      roles: [{ role, facilityId: null, permissions: [...ROLE_PERMISSIONS[role]] as Permission[] }],
    };
  }

  it("registers/searches patients, restricts clinical fields, schedules practitioners", async () => {
    const owner = await auth.registerOrganization({
      organizationName: "Phase Four Clinic",
      organizationSlug: `phase4-${suffix}`,
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Owner",
      ownerEmail: `owner4-${suffix}@example.com`,
      ownerPassword: "correct-horse-10",
      facility: { name: "Main", code: "MAIN", type: "multi_doctor_clinic" },
    });
    const { verifyAccessToken } = await import("../src/auth/crypto");
    const principal = await auth.resolvePrincipal(verifyAccessToken(owner.accessToken)!);
    expect(principal).not.toBeNull();
    const receptionist = asRole(principal!, "receptionist");
    const doctor = asRole(principal!, "doctor");
    const admin = asRole(principal!, "clinic_administrator");

    const facilities = await new PgAuthStore(pgPoolAdapter(pool)).withTenant(
      owner.organization.id,
      (tx) => tx.listFacilities(owner.organization.id),
    );
    const facilityId = facilities[0].id;

    const patientInput = {
      fullName: "Integration Patient",
      dateOfBirth: "1990-01-01",
      phone: "+8801711111111",
      contacts: [],
      identifiers: [{ identifierType: "nid", identifierValue: `nid-${suffix}` }],
      confirmDuplicate: false,
    };
    const patient = await clinic.registerPatient(receptionist, patientInput);
    expect(patient.patientNumber).toBe("P-000001");
    await expect(clinic.registerPatient(receptionist, patientInput)).rejects.toMatchObject({
      statusCode: 409,
    });
    const search = await clinic.searchPatients(receptionist, "integration", 1, 20);
    expect(search.total).toBe(1);

    const patientId = patient.id as string;
    await clinic.addAllergy(doctor, patientId, { substance: "Dust", severity: "mild" });
    const receptionistProfile = await clinic.getPatientProfile(receptionist, patientId);
    expect(receptionistProfile.clinical).toBeNull();
    const doctorProfile = await clinic.getPatientProfile(doctor, patientId);
    expect((doctorProfile.clinical as { allergies: unknown[] }).allergies).toHaveLength(1);

    const document = await clinic.uploadDocument(receptionist, patientId, {
      documentType: "lab_report",
      title: "Report",
      fileName: "report.pdf",
      mimeType: "application/pdf",
      contentBase64: Buffer.from("%PDF-1.4 integration").toString("base64"),
      facilityId,
    });
    const issued = await clinic.documentDownloadUrl(receptionist, patientId, document.id as string);
    expect(String(issued.url)).toContain("/patient-documents/download/");
    const accessActions = await clinicStore.withTenant(owner.organization.id, (tx) =>
      tx.listDocumentAccessActions(owner.organization.id, document.id as string),
    );
    expect(accessActions).toContain("download_url_issued");

    const practitioner = await clinic.createPractitioner(admin, {
      fullName: "Dr. Integration",
      specialty: "Medicine",
      registrationNumber: `REG-${suffix}`,
    });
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
    await clinic.addException(admin, practitionerId, {
      kind: "leave",
      startsOn: "2026-12-21",
      endsOn: "2026-12-21",
      startsAt: "10:00",
      endsAt: "11:00",
    });
    const slots = await clinic.availabilitySlots(receptionist, practitionerId, {
      facilityId,
      from: "2026-12-21",
      to: "2026-12-21",
    });
    const days = slots.days as Array<{ sessions: Array<{ slots: string[] }> }>;
    expect(days[0].sessions[0].slots).toEqual(["09:00", "09:30"]);

    // Cross-tenant: another organization cannot see the patient.
    const other = await auth.registerOrganization({
      organizationName: "Other Clinic",
      organizationSlug: `phase4-other-${suffix}`,
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Other Owner",
      ownerEmail: `other4-${suffix}@example.com`,
      ownerPassword: "correct-horse-10",
    });
    const otherPrincipal = await auth.resolvePrincipal(verifyAccessToken(other.accessToken)!);
    const otherSearch = await clinic.searchPatients(
      asRole(otherPrincipal!, "receptionist"),
      "integration",
      1,
      20,
    );
    expect(otherSearch.total).toBe(0);
    await expect(
      clinic.getPatientProfile(asRole(otherPrincipal!, "doctor"), patientId),
    ).rejects.toMatchObject({ statusCode: 404 });
  });
});

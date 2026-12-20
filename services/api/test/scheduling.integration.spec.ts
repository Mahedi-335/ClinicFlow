import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { ROLE_PERMISSIONS, type Permission, type Role } from "@clinicflow/shared";
import { AuthService, type Principal } from "../src/auth/auth.service";
import type { EmailProvider } from "../src/auth/email";
import { PgAuthStore, pgPoolAdapter } from "../src/auth/pg-store";
import { ClinicService } from "../src/clinic/clinic.service";
import { PgClinicStore } from "../src/clinic/pg-store";
import { QueueEvents } from "../src/clinic/queue-events";
import { SchedulingService } from "../src/clinic/scheduling.service";
import { MemoryDocumentStorage } from "../src/clinic/storage";

/**
 * Phase 5 integration test against a real migrated + seeded
 * PostgreSQL (migrations 0001-0005). Skips cleanly without
 * DATABASE_URL.
 */
const databaseUrl = process.env.DATABASE_URL;

describe.skipIf(!databaseUrl)("appointments and queue (PostgreSQL)", () => {
  const pool = new pg.Pool({ connectionString: databaseUrl });
  const email: EmailProvider = {
    sendPasswordReset: async () => undefined,
    sendInvitation: async () => undefined,
  };
  const auth = new AuthService(new PgAuthStore(pgPoolAdapter(pool)), email);
  const clinicStore = new PgClinicStore(pgPoolAdapter(pool));
  const clinic = new ClinicService(clinicStore, new MemoryDocumentStorage());
  const scheduling = new SchedulingService(clinicStore, new QueueEvents());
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

  it("books, conflicts, checks in with tokens, serves, completes, no-shows", async () => {
    const owner = await auth.registerOrganization({
      organizationName: "Phase Five Clinic",
      organizationSlug: `phase5-${suffix}`,
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Owner",
      ownerEmail: `owner5-${suffix}@example.com`,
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

    const practitioner = await clinic.createPractitioner(admin, {
      fullName: "Dr. Integration Five",
      specialty: "Medicine",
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
    const patientIds: string[] = [];
    for (const name of ["Integration One", "Integration Two", "Integration Three"]) {
      const patient = await clinic.registerPatient(receptionist, {
        fullName: name,
        phone: "+8801711111111",
        contacts: [],
        identifiers: [],
        confirmDuplicate: true,
      });
      patientIds.push(patient.id as string);
    }
    const book = (patientId: string, startsAt: string, endsAt: string) =>
      scheduling.createAppointment(receptionist, {
        patientId,
        practitionerId,
        facilityId,
        startsAt,
        endsAt,
        source: "booked",
        reasonCategory: "consultation",
        status: "confirmed",
        priority: 0,
        availabilityOverride: false,
        capacityOverride: false,
      } as never);

    // Monday 2027-01-04 09:00 Dhaka = 03:00Z.
    const first = await book(patientIds[0], "2027-01-04T03:00:00.000Z", "2027-01-04T03:30:00.000Z");
    expect(first.status).toBe("confirmed");
    expect(first.remindersScheduled).toBe(2);
    await expect(
      book(patientIds[1], "2027-01-04T03:15:00.000Z", "2027-01-04T03:45:00.000Z"),
    ).rejects.toMatchObject({ statusCode: 409 });
    const second = await book(
      patientIds[1],
      "2027-01-04T03:30:00.000Z",
      "2027-01-04T04:00:00.000Z",
    );
    const third = await book(patientIds[2], "2027-01-04T04:00:00.000Z", "2027-01-04T04:30:00.000Z");

    const checkedFirst = await scheduling.checkIn(receptionist, first.id as string);
    const checkedSecond = await scheduling.checkIn(receptionist, second.id as string);
    expect((checkedFirst.queueEntry as { tokenNumber: number }).tokenNumber).toBe(1);
    expect((checkedSecond.queueEntry as { tokenNumber: number }).tokenNumber).toBe(2);
    const queueId = checkedFirst.queueId as string;

    const called = await scheduling.callNext(receptionist, queueId);
    expect((called.queueEntry as { tokenNumber: number }).tokenNumber).toBe(1);
    const entryId = (called.queueEntry as { id: string }).id;
    await scheduling.servingEntry(doctor, entryId);
    const completed = await scheduling.completeEntry(doctor, entryId);
    expect((completed.appointment as { status: string }).status).toBe("completed");

    const noShow = await scheduling.markNoShow(receptionist, third.id as string, null);
    expect(noShow.status).toBe("no_show");
    const report = await scheduling.noShowReport(receptionist, {
      facilityId,
      from: "2027-01-04",
      to: "2027-01-04",
    });
    expect(report.total).toBe(1);

    // Cross-tenant invisibility.
    const other = await auth.registerOrganization({
      organizationName: "Other Five Clinic",
      organizationSlug: `phase5-other-${suffix}`,
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Other Owner",
      ownerEmail: `other5-${suffix}@example.com`,
      ownerPassword: "correct-horse-10",
    });
    const otherPrincipal = await auth.resolvePrincipal(verifyAccessToken(other.accessToken)!);
    await expect(
      scheduling.getAppointment(asRole(otherPrincipal!, "receptionist"), first.id as string),
    ).rejects.toMatchObject({ statusCode: 404 });
  });
});

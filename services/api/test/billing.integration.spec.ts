import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";
import { ROLE_PERMISSIONS, type Permission, type Role } from "@clinicflow/shared";
import { AuthService, type Principal } from "../src/auth/auth.service";
import type { EmailProvider } from "../src/auth/email";
import { PgAuthStore, pgPoolAdapter } from "../src/auth/pg-store";
import { BillingService } from "../src/clinic/billing.service";
import { ClinicService } from "../src/clinic/clinic.service";
import {
  MemoryNotificationAdapter,
  NotificationsService,
} from "../src/clinic/notifications.service";
import { PgClinicStore } from "../src/clinic/pg-store";
import { ReportsService } from "../src/clinic/reports.service";
import { MemoryDocumentStorage } from "../src/clinic/storage";
import { utcToZonedParts } from "../src/clinic/timezone";

/**
 * Phase 7 integration test against a real migrated + seeded
 * PostgreSQL (migrations 0001-0007). Skips cleanly without
 * DATABASE_URL.
 */
const databaseUrl = process.env.DATABASE_URL;

describe.skipIf(!databaseUrl)("billing, notifications, reports (PostgreSQL)", () => {
  const pool = new pg.Pool({ connectionString: databaseUrl });
  const email: EmailProvider = {
    sendPasswordReset: async () => undefined,
    sendInvitation: async () => undefined,
  };
  const auth = new AuthService(new PgAuthStore(pgPoolAdapter(pool)), email);
  const clinicStore = new PgClinicStore(pgPoolAdapter(pool));
  const clinic = new ClinicService(clinicStore, new MemoryDocumentStorage());
  const billingService = new BillingService(clinicStore);
  const notifications = new NotificationsService(clinicStore, {
    in_app: new MemoryNotificationAdapter("in_app"),
    sms: new MemoryNotificationAdapter("sms"),
    email: new MemoryNotificationAdapter("email"),
    push: new MemoryNotificationAdapter("push"),
  });
  const reports = new ReportsService(clinicStore);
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

  it("catalog -> invoice -> partial pay -> receipt -> refund -> reports -> export", async () => {
    const owner = await auth.registerOrganization({
      organizationName: "Phase Seven Clinic",
      organizationSlug: `phase7-${suffix}`,
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Owner",
      ownerEmail: `owner7-${suffix}@example.com`,
      ownerPassword: "correct-horse-10",
      facility: { name: "Main", code: "MAIN", type: "multi_doctor_clinic" },
    });
    const { verifyAccessToken } = await import("../src/auth/crypto");
    const principal = await auth.resolvePrincipal(verifyAccessToken(owner.accessToken)!);
    expect(principal).not.toBeNull();
    const ownerPrincipal = principal!;
    const admin = asRole(ownerPrincipal, "clinic_administrator");
    const billing = asRole(ownerPrincipal, "billing_officer");
    const receptionist = asRole(ownerPrincipal, "receptionist");
    for (const rolePrincipal of [admin, billing, receptionist]) {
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
    const today = utcToZonedParts(new Date(), "Asia/Dhaka").date;

    const practitioner = await clinic.createPractitioner(admin, {
      fullName: "Dr. Integration Seven",
      userId: ownerPrincipal.userId,
      consultationFeeMinor: 50000,
      consultationFeeCurrency: "BDT",
    } as never);
    const patient = await clinic.registerPatient(receptionist, {
      fullName: "Integration Patient",
      phone: "+8801712345601",
      contacts: [],
      identifiers: [],
      confirmDuplicate: false,
    } as never);
    const patientId = patient.id as string;
    const encounterId = randomUUID();
    const now = new Date();
    await clinicStore.withTenant(owner.organization.id, async (tx) => {
      await tx.createEncounter({
        id: encounterId,
        organizationId: owner.organization.id,
        facilityId,
        patientId,
        practitionerId: practitioner.id as string,
        appointmentId: null,
        queueEntryId: null,
        status: "completed",
        chiefComplaint: null,
        startedAt: now,
        completedAt: now,
        cancelledAt: null,
        cancelReason: null,
        createdByUserId: ownerPrincipal.userId,
        version: 1,
        createdAt: now,
        updatedAt: now,
      });
      const catalogId = randomUUID();
      await tx.createDiagnosticCatalogItem({
        id: catalogId,
        organizationId: owner.organization.id,
        code: `CBC-${suffix}`,
        name: "Complete Blood Count",
        category: "hematology",
        specimenType: "blood",
        priceMinor: 40000,
        currency: "BDT",
        referenceRange: null,
        turnaroundHours: 6,
        status: "active",
        createdAt: now,
        updatedAt: now,
      });
      const orderId = randomUUID();
      await tx.createDiagnosticOrder(
        {
          id: orderId,
          organizationId: owner.organization.id,
          facilityId,
          patientId,
          encounterId,
          practitionerId: practitioner.id as string,
          orderedByUserId: ownerPrincipal.userId,
          status: "ordered",
          priority: "routine",
          clinicalIndication: null,
          cancelReason: null,
          version: 1,
          createdAt: now,
          updatedAt: now,
        },
        [
          {
            id: randomUUID(),
            organizationId: owner.organization.id,
            orderId,
            catalogItemId: catalogId,
            status: "ordered",
            priceMinor: 40000,
            currency: "BDT",
            specimenId: null,
            collectedByUserId: null,
            collectedAt: null,
            processingAt: null,
            completedAt: null,
            cancelReason: null,
            version: 1,
            createdAt: now,
            updatedAt: now,
          },
        ],
      );
    });

    const invoice = await billingService.createInvoice(billing, {
      facilityId,
      patientId,
      encounterId,
      discountMinor: 0,
      lines: [],
      includeConsultationCharge: true,
      includeDiagnosticCharges: true,
      issueImmediately: true,
    } as never);
    expect(invoice.invoiceNumber).toBe("INV-000001");
    expect(invoice.totalMinor).toBe(90000);
    const invoiceId = invoice.id as string;

    const partial = await billingService.recordPayment(billing, invoiceId, {
      method: "mobile_banking",
      amountMinor: 40000,
      reference: "TXN-7",
      idempotencyKey: `pay7-${suffix}`,
    } as never);
    expect((partial.invoice as Record<string, unknown>).balanceDueMinor).toBe(50000);
    const replay = await billingService.recordPayment(billing, invoiceId, {
      method: "mobile_banking",
      amountMinor: 40000,
      idempotencyKey: `pay7-${suffix}`,
    } as never);
    expect(replay.idempotentReplay).toBe(true);

    const receipt = await billingService.receiptData(billing, invoiceId);
    expect((receipt.invoice as Record<string, unknown>).balanceDueMinor).toBe(50000);

    const refund = await billingService.requestRefund(billing, invoiceId, {
      amountMinor: 10000,
      reason: "partial service",
      method: "mobile_banking",
    } as never);
    const approved = await billingService.approveRefund(
      ownerPrincipal,
      (refund.refund as Record<string, unknown>).id as string,
      {} as never,
    );
    expect((approved.invoice as Record<string, unknown>).balanceDueMinor).toBe(60000);

    const processed = await notifications.processDue(admin, { limit: 100 } as never);
    expect(Number(processed.sent) + Number(processed.delivered)).toBeGreaterThan(0);

    const dashboard = await reports.dashboard(admin, { facilityId, date: today } as never);
    expect((dashboard.revenue as Record<string, unknown>).netCollectedMinor).toBe(30000);

    const job = await reports.createExportJob(admin, {
      reportType: "revenue",
      format: "csv",
      facilityId,
      from: today,
      to: today,
    } as never);
    const done = await reports.processExportJob(admin, job.id as string);
    expect(done.status).toBe("completed");

    const audit = await reports.searchAudit(ownerPrincipal, {
      action: "billing.",
      page: 1,
      pageSize: 20,
    } as never);
    expect(Number(audit.total)).toBeGreaterThan(0);

    // Cross-tenant: a second organization cannot see the invoice.
    const other = await auth.registerOrganization({
      organizationName: "Other Clinic",
      organizationSlug: `phase7-other-${suffix}`,
      timezone: "Asia/Dhaka",
      defaultCurrency: "BDT",
      defaultLocale: "en",
      ownerDisplayName: "Other",
      ownerEmail: `other7-${suffix}@example.com`,
      ownerPassword: "correct-horse-10",
    });
    const otherPrincipal = await auth.resolvePrincipal(verifyAccessToken(other.accessToken)!);
    await expect(billingService.getInvoice(otherPrincipal!, invoiceId)).rejects.toThrow(
      /not found/,
    );
  });
});

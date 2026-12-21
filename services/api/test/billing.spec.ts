import { describe, expect, it } from "vitest";
import { ROLE_PERMISSIONS, type Permission, type Role } from "@clinicflow/shared";
import type { Principal } from "../src/auth/auth.service";
import { BillingService, computeInvoiceTotals, taxForLine } from "../src/clinic/billing.service";
import { ClinicService } from "../src/clinic/clinic.service";
import { MemoryClinicStore } from "../src/clinic/memory-store";
import {
  MemoryNotificationAdapter,
  NotificationsService,
  renderNotificationTemplate,
} from "../src/clinic/notifications.service";
import { ReportsService, stripSecrets, toCsv } from "../src/clinic/reports.service";
import { MemoryDocumentStorage } from "../src/clinic/storage";
import { utcToZonedParts } from "../src/clinic/timezone";

const ORG = "11111111-1111-4111-8111-111111111111";
const OTHER_ORG = "99999999-9999-4999-8999-999999999999";
const FACILITY = "22222222-2222-4222-8222-222222222222";
const OWNER_USER = "a1111111-1111-4111-8111-111111111111";
const ADMIN_USER = "a2222222-2222-4222-8222-222222222222";
const ADMIN2_USER = "a3333333-3333-4333-8333-333333333333";
const BILLING_USER = "a4444444-4444-4444-8444-444444444444";
const DOCTOR_USER = "a5555555-5555-4555-8555-555555555555";
const AUDITOR_USER = "a6666666-6666-4666-8666-666666666666";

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

const owner = () => principal("organization_owner", OWNER_USER);
const admin = () => principal("clinic_administrator", ADMIN_USER);
const admin2 = () => principal("clinic_administrator", ADMIN2_USER);
const billing = () => principal("billing_officer", BILLING_USER);
const doctor = () => principal("doctor", DOCTOR_USER);
const receptionist = () => principal("receptionist", "a7777777-7777-4777-8777-777777777777");
const auditor = () => principal("auditor", AUDITOR_USER);

interface Setup {
  store: MemoryClinicStore;
  billingService: BillingService;
  notifications: NotificationsService;
  reports: ReportsService;
  smsAdapter: MemoryNotificationAdapter;
  practitionerId: string;
  patientId: string;
  encounterId: string;
  diagnosticItemId: string;
  today: string;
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
  const clinic = new ClinicService(store, new MemoryDocumentStorage());
  const practitioner = await clinic.createPractitioner(admin(), {
    fullName: "Dr. Consult",
    userId: DOCTOR_USER,
    consultationFeeMinor: 50000,
    consultationFeeCurrency: "BDT",
  } as never);
  const practitionerId = practitioner.id as string;
  const patient = await clinic.registerPatient(receptionist(), {
    fullName: "Ayesha Rahman",
    phone: "+8801712345600",
    email: "ayesha@example.com",
    dateOfBirth: "1995-05-01",
    sex: "female",
    bloodGroup: "B+",
    contacts: [],
    identifiers: [],
    confirmDuplicate: false,
  } as never);
  const patientId = patient.id as string;
  const now = new Date();
  const today = utcToZonedParts(now, "Asia/Dhaka").date;
  const encounterId = "b1111111-1111-4111-8111-111111111111";
  store.encounters.push({
    id: encounterId,
    organizationId: ORG,
    facilityId: FACILITY,
    patientId,
    practitionerId,
    appointmentId: null,
    queueEntryId: null,
    status: "completed",
    chiefComplaint: "fever",
    startedAt: new Date(now.getTime() - 60 * 60_000),
    completedAt: now,
    cancelledAt: null,
    cancelReason: null,
    createdByUserId: DOCTOR_USER,
    version: 1,
    createdAt: now,
    updatedAt: now,
  });
  const catalogId = "b2222222-2222-4222-8222-222222222222";
  store.diagnosticCatalog.push({
    id: catalogId,
    organizationId: ORG,
    code: "CBC",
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
  const orderId = "b3333333-3333-4333-8333-333333333333";
  store.diagnosticOrders.push({
    id: orderId,
    organizationId: ORG,
    facilityId: FACILITY,
    patientId,
    encounterId,
    practitionerId,
    orderedByUserId: DOCTOR_USER,
    status: "ordered",
    priority: "routine",
    clinicalIndication: "fever workup",
    cancelReason: null,
    version: 1,
    createdAt: now,
    updatedAt: now,
  });
  const diagnosticItemId = "b4444444-4444-4444-8444-444444444444";
  store.diagnosticOrderItems.push({
    id: diagnosticItemId,
    organizationId: ORG,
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
  });
  const smsAdapter = new MemoryNotificationAdapter("sms");
  const adapters = {
    in_app: new MemoryNotificationAdapter("in_app"),
    sms: smsAdapter,
    email: new MemoryNotificationAdapter("email"),
    push: new MemoryNotificationAdapter("push"),
  };
  return {
    store,
    billingService: new BillingService(store),
    notifications: new NotificationsService(store, adapters),
    reports: new ReportsService(store),
    smsAdapter,
    practitionerId,
    patientId,
    encounterId,
    diagnosticItemId,
    today,
  };
}

async function issuedEncounterInvoice(s: Setup): Promise<Record<string, unknown>> {
  return s.billingService.createInvoice(billing(), {
    facilityId: FACILITY,
    patientId: s.patientId,
    encounterId: s.encounterId,
    discountMinor: 0,
    lines: [],
    includeConsultationCharge: true,
    includeDiagnosticCharges: true,
    issueImmediately: true,
  } as never);
}

describe("invoice math", () => {
  it("rounds tax half up per line with exact integer math", () => {
    expect(taxForLine(1050, 500)).toBe(53);
    expect(taxForLine(1049, 500)).toBe(52);
    const totals = computeInvoiceTotals(
      [{ quantity: 2, unitPriceMinor: 10005, discountMinor: 10, taxRateBps: 500 }],
      500,
    );
    expect(totals).toEqual({
      subtotalMinor: 20010,
      discountMinor: 510,
      taxMinor: 1000,
      totalMinor: 20500,
      lineTaxMinor: [1000],
    });
    expect(() =>
      computeInvoiceTotals(
        [{ quantity: 1, unitPriceMinor: 100, discountMinor: 101, taxRateBps: 0 }],
        0,
      ),
    ).toThrow(/line discount/);
  });

  it("renders generic templates without clinical detail", () => {
    const result = renderNotificationTemplate("result_ready", { clinicName: "Test Clinic" });
    expect(result.body).not.toMatch(/diagnosis|result value|mg/i);
    expect(toCsv([{ a: "x,y", b: 1 }])).toBe('a,b\n"x,y",1');
    expect(stripSecrets({ action: "x", refreshToken: "no", nested: { password: "no" } })).toEqual({
      action: "x",
      nested: {},
    });
  });
});

describe("billing flow", () => {
  it("builds an invoice from consultation + diagnostics and blocks double billing", async () => {
    const s = await setup();
    const service = await s.billingService.createCatalogItem(billing(), {
      code: "ECG",
      name: "ECG",
      category: "procedure",
      priceMinor: 30000,
      currency: "BDT",
      taxRateBps: 500,
      status: "active",
    } as never);
    const invoice = await issuedEncounterInvoice(s);
    expect(invoice.invoiceNumber).toBe("INV-000001");
    expect(invoice.status).toBe("issued");
    expect(invoice.totalMinor).toBe(90000);
    expect((invoice.lines as unknown[]).length).toBe(2);

    await expect(issuedEncounterInvoice(s)).rejects.toThrow(/already billed/);

    // Diagnostic re-pull skips billed items; manual catalog line works.
    const second = await s.billingService.createInvoice(billing(), {
      facilityId: FACILITY,
      patientId: s.patientId,
      encounterId: s.encounterId,
      discountMinor: 0,
      lines: [{ serviceCatalogItemId: service.id, quantity: 1, discountMinor: 0 }],
      includeConsultationCharge: false,
      includeDiagnosticCharges: true,
      issueImmediately: true,
    } as never);
    expect(second.invoiceNumber).toBe("INV-000002");
    expect(second.subtotalMinor).toBe(30000);
    expect(second.taxMinor).toBe(1500);
    expect(second.totalMinor).toBe(31500);
    expect((second.lines as unknown[]).length).toBe(1);
  });

  it("handles partial payment, overpayment, idempotency and receipt", async () => {
    const s = await setup();
    const invoice = await issuedEncounterInvoice(s);
    const invoiceId = invoice.id as string;
    await expect(
      s.billingService.recordPayment(billing(), invoiceId, {
        method: "cash",
        amountMinor: 90001,
      } as never),
    ).rejects.toThrow(/exceeds the balance/);

    const first = await s.billingService.recordPayment(billing(), invoiceId, {
      method: "mobile_banking",
      amountMinor: 40000,
      reference: "TXN-1",
      idempotencyKey: "pay-1",
    } as never);
    expect(first.idempotentReplay).toBe(false);
    expect((first.invoice as Record<string, unknown>).status).toBe("partially_paid");
    expect((first.invoice as Record<string, unknown>).balanceDueMinor).toBe(50000);

    const replay = await s.billingService.recordPayment(billing(), invoiceId, {
      method: "mobile_banking",
      amountMinor: 40000,
      idempotencyKey: "pay-1",
    } as never);
    expect(replay.idempotentReplay).toBe(true);
    expect(s.store.payments).toHaveLength(1);

    const second = await s.billingService.recordPayment(billing(), invoiceId, {
      method: "cash",
      amountMinor: 50000,
    } as never);
    expect((second.invoice as Record<string, unknown>).status).toBe("paid");
    expect((second.invoice as Record<string, unknown>).balanceDueMinor).toBe(0);

    const receipt = await s.billingService.receiptData(billing(), invoiceId);
    expect((receipt.invoice as Record<string, unknown>).paidStamp).toBe(true);
    expect((receipt.payments as unknown[]).length).toBe(2);
    expect(JSON.stringify(receipt)).not.toContain("fever workup");

    const queued = await s.notifications.listNotifications(admin(), {
      templateCode: "payment_receipt",
      page: 1,
      pageSize: 20,
    } as never);
    expect(queued.total).toBe(2);
  });

  it("enforces refund approval separation and adjustment closing", async () => {
    const s = await setup();
    const invoice = await issuedEncounterInvoice(s);
    const invoiceId = invoice.id as string;
    await s.billingService.recordPayment(billing(), invoiceId, {
      method: "card",
      amountMinor: 90000,
      reference: "CARD-1",
    } as never);

    await expect(
      s.billingService.requestRefund(billing(), invoiceId, {
        amountMinor: 90001,
        reason: "too much",
        method: "card",
      } as never),
    ).rejects.toThrow(/refundable/);

    const requested = await s.billingService.requestRefund(billing(), invoiceId, {
      amountMinor: 90000,
      reason: "service cancelled",
      method: "card",
      returnReference: "RF-1",
    } as never);
    const refundId = (requested.refund as Record<string, unknown>).id as string;
    // Billing officer has no refunds.approve; a clinic administrator
    // (a different user) approves.
    await expect(s.billingService.approveRefund(billing(), refundId, {} as never)).rejects.toThrow(
      /missing permission/,
    );
    const approved = await s.billingService.approveRefund(admin(), refundId, {} as never);
    expect((approved.refund as Record<string, unknown>).status).toBe("approved");
    // Refund reopens the balance until a credit adjustment closes it.
    expect((approved.invoice as Record<string, unknown>).balanceDueMinor).toBe(90000);
    const closed = await s.billingService.addAdjustment(billing(), invoiceId, {
      kind: "credit",
      amountMinor: 90000,
      reason: "service cancelled",
    } as never);
    expect(closed.status).toBe("refunded");
    expect(closed.balanceDueMinor).toBe(0);

    // Self-approval is blocked even for the owner.
    const invoice2 = await s.billingService.createInvoice(billing(), {
      facilityId: FACILITY,
      patientId: s.patientId,
      discountMinor: 0,
      lines: [{ description: "Dressing", quantity: 1, unitPriceMinor: 10000, discountMinor: 0 }],
      includeConsultationCharge: false,
      includeDiagnosticCharges: false,
      issueImmediately: true,
    } as never);
    await s.billingService.recordPayment(
      owner(),
      invoice2.id as string,
      {
        method: "cash",
        amountMinor: 10000,
      } as never,
    );
    const own = await s.billingService.requestRefund(
      owner(),
      invoice2.id as string,
      {
        amountMinor: 10000,
        reason: "mistake",
        method: "cash",
      } as never,
    );
    await expect(
      s.billingService.approveRefund(
        owner(),
        (own.refund as Record<string, unknown>).id as string,
        {} as never,
      ),
    ).rejects.toThrow(/cannot approve their own/);
    const rejected = await s.billingService
      .rejectRefund(
        owner(),
        (own.refund as Record<string, unknown>).id as string,
        { note: "not valid" } as never,
      )
      .catch((error: Error) => error);
    // Rejecting own request is also separation-blocked; record stays requested.
    expect(rejected).toBeInstanceOf(Error);
  });

  it("voids only before payment and releases source charges", async () => {
    const s = await setup();
    const invoice = await issuedEncounterInvoice(s);
    const voided = await s.billingService.voidInvoice(
      billing(),
      invoice.id as string,
      {
        reason: "wrong patient",
      } as never,
    );
    expect(voided.status).toBe("void");
    const rebilled = await issuedEncounterInvoice(s);
    expect(rebilled.invoiceNumber).toBe("INV-000002");
    await s.billingService.recordPayment(
      billing(),
      rebilled.id as string,
      {
        method: "cash",
        amountMinor: 1000,
      } as never,
    );
    await expect(
      s.billingService.voidInvoice(
        billing(),
        rebilled.id as string,
        {
          reason: "too late",
        } as never,
      ),
    ).rejects.toThrow(/cannot be voided/);
  });

  it("supports draft edit with optimistic version then issue", async () => {
    const s = await setup();
    const draft = await s.billingService.createInvoice(billing(), {
      facilityId: FACILITY,
      patientId: s.patientId,
      discountMinor: 0,
      lines: [{ description: "Visit", quantity: 1, unitPriceMinor: 20000, discountMinor: 0 }],
      includeConsultationCharge: false,
      includeDiagnosticCharges: false,
      issueImmediately: false,
    } as never);
    expect(draft.invoiceNumber).toBeNull();
    await expect(
      s.billingService.updateInvoiceDraft(
        billing(),
        draft.id as string,
        {
          version: 99,
          discountMinor: 1000,
        } as never,
      ),
    ).rejects.toThrow(/changed/);
    const updated = await s.billingService.updateInvoiceDraft(
      billing(),
      draft.id as string,
      {
        version: 1,
        discountMinor: 1000,
      } as never,
    );
    expect(updated.totalMinor).toBe(19000);
    const issued = await s.billingService.issueInvoice(billing(), draft.id as string);
    expect(issued.invoiceNumber).toBe("INV-000001");
    expect(issued.status).toBe("issued");
  });

  it("denies receptionist billing and cross-tenant reads", async () => {
    const s = await setup();
    const invoice = await issuedEncounterInvoice(s);
    await expect(s.billingService.getInvoice(receptionist(), invoice.id as string)).rejects.toThrow(
      /missing permission/,
    );
    await expect(
      s.billingService.getInvoice(
        principal("billing_officer", BILLING_USER, OTHER_ORG),
        invoice.id as string,
      ),
    ).rejects.toThrow(/not found/);
    await expect(
      s.reports.report(doctor(), "revenue", { from: s.today, to: s.today } as never),
    ).rejects.toThrow(/missing permission/);
  });
});

describe("notifications delivery", () => {
  it("suppresses opted-out SMS but never critical staff in-app", async () => {
    const s = await setup();
    await s.notifications.setPreference(receptionist(), s.patientId, {
      channel: "sms",
      optedOut: true,
    } as never);
    await s.notifications.createNotification(receptionist(), {
      facilityId: FACILITY,
      patientId: s.patientId,
      channel: "sms",
      templateCode: "queue_called",
      variables: { tokenNumber: "5", roomName: "Room 1" },
      critical: false,
    } as never);
    await s.store.createNotification({
      id: "c1111111-1111-4111-8111-111111111111",
      organizationId: ORG,
      facilityId: FACILITY,
      recipientUserId: DOCTOR_USER,
      patientId: s.patientId,
      channel: "in_app",
      status: "pending",
      templateCode: "diagnostic_result_critical",
      title: "Critical diagnostic result",
      body: "Review now",
      payload: {},
      scheduledAt: null,
      dedupeKey: "critical-1",
      createdAt: new Date(),
    });
    const summary = await s.notifications.processDue(admin(), { limit: 100 } as never);
    expect(summary.suppressed).toBe(1);
    expect(summary.delivered).toBe(1);
    expect(s.smsAdapter.sent).toHaveLength(0);
  });

  it("retries failures with backoff and logs attempts", async () => {
    const s = await setup();
    s.smsAdapter.failuresRemaining = 1;
    const created = await s.notifications.createNotification(receptionist(), {
      facilityId: FACILITY,
      patientId: s.patientId,
      channel: "sms",
      templateCode: "appointment_reminder",
      variables: { date: s.today, time: "10:00" },
      critical: false,
    } as never);
    const first = await s.notifications.processDue(admin(), { limit: 100 } as never);
    expect(first.failed).toBe(1);
    const afterFail = await s.notifications.getNotification(admin(), created.id as string);
    expect(afterFail.status).toBe("failed");
    expect(afterFail.attemptCount).toBe(1);
    expect((afterFail.attempts as unknown[]).length).toBe(1);
    expect(afterFail.nextAttemptAt).not.toBeNull();

    const tooEarly = await s.notifications.processDue(admin(), {
      asOf: new Date().toISOString(),
      limit: 100,
    } as never);
    expect(tooEarly.processed).toBe(0);

    const later = new Date(Date.now() + 2 * 60_000).toISOString();
    const second = await s.notifications.processDue(admin(), {
      asOf: later,
      limit: 100,
    } as never);
    expect(second.sent).toBe(1);
    const done = await s.notifications.getNotification(admin(), created.id as string);
    expect(done.status).toBe("sent");
    expect((done.attempts as unknown[]).length).toBe(2);
    expect(s.smsAdapter.sent).toHaveLength(1);
  });

  it("marks read once, idempotently, tenant-scoped and permission-gated", async () => {
    const s = await setup();
    const created = await s.notifications.createNotification(receptionist(), {
      facilityId: FACILITY,
      patientId: s.patientId,
      channel: "in_app",
      templateCode: "queue_called",
      variables: { tokenNumber: "5", roomName: "Room 1" },
      critical: false,
    } as never);
    expect(created.readAt).toBeNull();

    // No reports.read / exports.manage: cannot mark read.
    await expect(
      s.notifications.markNotificationRead(doctor(), created.id as string),
    ).rejects.toMatchObject({ statusCode: 403 });
    // Another organization's principal: 404, no leak.
    await expect(
      s.notifications.markNotificationRead(
        principal("clinic_administrator", ADMIN2_USER, OTHER_ORG),
        created.id as string,
      ),
    ).rejects.toMatchObject({ statusCode: 404 });

    const read = await s.notifications.markNotificationRead(admin(), created.id as string);
    expect(read.readAt).not.toBeNull();
    expect(read.readByUserId).toBe(ADMIN_USER);
    // Idempotent: same read state, no second audit row.
    const again = await s.notifications.markNotificationRead(admin2(), created.id as string);
    expect(again.readAt).toEqual(read.readAt);
    expect(again.readByUserId).toBe(ADMIN_USER);
    const listed = await s.notifications.listNotifications(admin(), {
      page: 1,
      pageSize: 20,
    } as never);
    const item = (listed.items as Array<Record<string, unknown>>).find((n) => n.id === created.id);
    expect(item?.readAt).not.toBeNull();
  });

  it("manual retry re-queues failed, rejects others and non-admins", async () => {
    const s = await setup();
    s.smsAdapter.alwaysFail = true;
    const created = await s.notifications.createNotification(receptionist(), {
      facilityId: FACILITY,
      patientId: s.patientId,
      channel: "sms",
      templateCode: "appointment_reminder",
      variables: { date: s.today, time: "10:00" },
      critical: false,
    } as never);
    // Still pending: not retryable.
    await expect(
      s.notifications.retryNotification(admin(), created.id as string),
    ).rejects.toMatchObject({ statusCode: 409 });
    await s.notifications.processDue(admin(), { limit: 100 } as never);
    const failed = await s.notifications.getNotification(admin(), created.id as string);
    expect(failed.status).toBe("failed");
    // reports.read alone (billing officer) is not enough to retry.
    await expect(
      s.notifications.retryNotification(billing(), created.id as string),
    ).rejects.toMatchObject({ statusCode: 403 });
    const retried = await s.notifications.retryNotification(admin(), created.id as string);
    expect(retried.status).toBe("pending");
    expect(retried.failureReason).toBeNull();
    expect(retried.attemptCount).toBe(0);
  });
});

describe("dashboard, reports, exports, audit, data export", () => {
  async function seedOperations(s: Setup): Promise<void> {
    const now = new Date();
    const appointment = (id: string, status: string) => ({
      id,
      organizationId: ORG,
      facilityId: FACILITY,
      patientId: s.patientId,
      practitionerId: s.practitionerId,
      departmentId: null,
      roomId: null,
      status: status as never,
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
    s.store.appointments.push(
      appointment("d1111111-1111-4111-8111-111111111111", "completed"),
      appointment("d2222222-2222-4222-8222-222222222222", "no_show"),
      appointment("d3333333-3333-4333-8333-333333333333", "waiting" as never),
    );
    s.store.appointments[2].status = "checked_in" as never;
    s.store.queueEntries.push({
      id: "d4444444-4444-4444-8444-444444444444",
      organizationId: ORG,
      facilityId: FACILITY,
      queueId: "d5555555-5555-4555-8555-555555555555",
      patientId: s.patientId,
      appointmentId: null,
      tokenNumber: 1,
      serviceDate: s.today,
      status: "completed",
      priority: 0,
      checkedInAt: new Date(now.getTime() - 40 * 60_000),
      calledAt: new Date(now.getTime() - 15 * 60_000),
      recallCount: 0,
      servingAt: new Date(now.getTime() - 10 * 60_000),
      skippedAt: null,
      completedAt: now,
      version: 1,
      createdAt: now,
      updatedAt: now,
    });
  }

  it("computes dashboard and report aggregates", async () => {
    const s = await setup();
    await seedOperations(s);
    const invoice = await issuedEncounterInvoice(s);
    await s.billingService.recordPayment(
      billing(),
      invoice.id as string,
      {
        method: "cash",
        amountMinor: 90000,
      } as never,
    );

    const dashboard = await s.reports.dashboard(admin(), {
      facilityId: FACILITY,
      date: s.today,
    } as never);
    expect((dashboard.appointments as Record<string, unknown>).noShows).toBe(1);
    expect((dashboard.queue as Record<string, unknown>).averageWaitMinutes).toBe(30);
    expect(dashboard.consultationsCompleted).toBe(1);
    expect((dashboard.revenue as Record<string, unknown>).netCollectedMinor).toBe(90000);
    expect(dashboard.outstandingBalanceMinor).toBe(0);

    const revenue = await s.reports.report(billing(), "revenue", {
      facilityId: FACILITY,
      from: s.today,
      to: s.today,
    } as never);
    expect((revenue.summary as Record<string, unknown>).netCollectedMinor).toBe(90000);
    const categories = (revenue.summary as Record<string, unknown>).byCategory as Array<
      Record<string, unknown>
    >;
    expect(categories.find((c) => c.category === "consultation")?.amountMinor).toBe(50000);
    expect(categories.find((c) => c.category === "diagnostic")?.amountMinor).toBe(40000);

    const noShow = await s.reports.report(admin(), "no_show", {
      facilityId: FACILITY,
      from: s.today,
      to: s.today,
    } as never);
    expect((noShow.summary as Record<string, unknown>).totalNoShows).toBe(1);

    const workload = await s.reports.report(admin(), "workload", {
      facilityId: FACILITY,
      from: s.today,
      to: s.today,
    } as never);
    expect((workload.summary as Record<string, unknown>).totalConsultations).toBe(1);

    const queueWait = await s.reports.report(admin(), "queue_wait", {
      facilityId: FACILITY,
      from: s.today,
      to: s.today,
    } as never);
    expect((queueWait.rows as Array<Record<string, unknown>>)[0].averageWaitMinutes).toBe(30);
  });

  it("runs async export jobs and guards audit export", async () => {
    const s = await setup();
    await seedOperations(s);
    const invoice = await issuedEncounterInvoice(s);
    await s.billingService.recordPayment(
      billing(),
      invoice.id as string,
      {
        method: "cash",
        amountMinor: 90000,
      } as never,
    );

    const job = await s.reports.createExportJob(admin(), {
      reportType: "revenue",
      format: "csv",
      facilityId: FACILITY,
      from: s.today,
      to: s.today,
    } as never);
    expect(job.status).toBe("pending");
    const processed = await s.reports.processExportJob(admin(), job.id as string);
    expect(processed.status).toBe("completed");
    expect(processed.rowCount).toBe(1);
    const download = await s.reports.downloadExportJob(admin(), job.id as string);
    expect(String(download.content)).toContain("90000");
    expect(download.filename).toContain("revenue");

    // Admin has exports.manage but not audit.read.
    await expect(
      s.reports.createExportJob(admin(), {
        reportType: "audit",
        format: "csv",
        from: s.today,
        to: s.today,
      } as never),
    ).rejects.toThrow(/audit\.read/);
    const auditJob = await s.reports.createExportJob(owner(), {
      reportType: "audit",
      format: "json",
      from: s.today,
      to: s.today,
    } as never);
    const auditDone = await s.reports.processExportJob(owner(), auditJob.id as string);
    expect(auditDone.status).toBe("completed");
    expect(Number(auditDone.rowCount)).toBeGreaterThan(0);
  });

  it("searches audit with filters and strips secrets", async () => {
    const s = await setup();
    await issuedEncounterInvoice(s);
    await s.store.audit({
      organizationId: ORG,
      actorUserId: BILLING_USER,
      action: "test.secret",
      entityType: "invoice",
      entityId: null,
      after: { refreshToken: "should-not-show", amountMinor: 5 },
    });
    const result = await s.reports.searchAudit(auditor(), {
      action: "billing.invoice",
      page: 1,
      pageSize: 20,
    } as never);
    expect(result.total).toBeGreaterThan(0);
    const secret = await s.reports.searchAudit(auditor(), {
      action: "test.secret",
      page: 1,
      pageSize: 20,
    } as never);
    expect(JSON.stringify(secret)).not.toContain("should-not-show");
    await expect(
      s.reports.searchAudit(admin(), { page: 1, pageSize: 20 } as never),
    ).rejects.toThrow(/audit\.read/);
  });

  it("requires different-user approval for data export bundles", async () => {
    const s = await setup();
    await issuedEncounterInvoice(s);
    const request = await s.reports.createDataExportRequest(admin(), {
      scope: "patient",
      patientId: s.patientId,
      reason: "patient request",
    } as never);
    await expect(
      s.reports.decideDataExportRequest(admin(), request.id as string, true, {} as never),
    ).rejects.toThrow(/cannot approve their own/);
    // Admin approver has no encounters.read: no clinical content.
    const approved = await s.reports.decideDataExportRequest(
      admin2(),
      request.id as string,
      true,
      {} as never,
    );
    expect(approved.status).toBe("ready");
    const download = await s.reports.downloadDataExport(admin(), request.id as string);
    const bundle = download.bundle as Record<string, unknown>;
    expect(bundle.clinicalContentIncluded).toBe(false);
    expect(JSON.stringify(bundle)).not.toContain("B+");
    expect((bundle.invoices as unknown[]).length).toBe(1);

    // Owner approver includes clinical content.
    const request2 = await s.reports.createDataExportRequest(admin(), {
      scope: "patient",
      patientId: s.patientId,
    } as never);
    await s.reports.decideDataExportRequest(owner(), request2.id as string, true, {} as never);
    const download2 = await s.reports.downloadDataExport(owner(), request2.id as string);
    expect((download2.bundle as Record<string, unknown>).clinicalContentIncluded).toBe(true);
  });
});

import { randomUUID } from "node:crypto";
import type {
  InvoiceAdjustmentInput,
  InvoiceCreateInput,
  InvoiceLineInput,
  InvoiceListQuery,
  InvoiceUpdateInput,
  InvoiceVoidInput,
  PaymentCreateInput,
  Permission,
  RefundDecisionInput,
  RefundRequestInput,
  ServiceCatalogCreateInput,
  ServiceCatalogListQuery,
  ServiceCatalogUpdateInput,
} from "@clinicflow/shared";
import {
  principalHasPermission,
  principalHasPermissionInScope,
  type Principal,
  type RequestMeta,
} from "../auth/auth.service";
import { ClinicError } from "./clinic.service";
import { auditClinical } from "./consultation.service";
import {
  ClinicStoreConflict,
  type ClinicStore,
  type InvoiceItemRecord,
  type InvoiceRecord,
  type PaymentRecord,
  type RefundRecord,
  type ServiceCatalogRecord,
} from "./store";

/**
 * Phase 7: billing.
 *
 * Money rules locked here:
 * - Integer minor units only; currency explicit on every record.
 * - The server calculates all totals. Client totals are not in any
 *   schema and are never trusted.
 * - Tax is per line on (line total - line discount), rounded half
 *   up to the nearest minor unit. The invoice-level discount is a
 *   post-tax discount.
 * - Payments and approved refunds are append-only ledger entries.
 *   Balance due = total + adjustments - (payments - approved
 *   refunds). A refund therefore reopens the balance; a credit /
 *   write-off adjustment closes a cancelled-service invoice.
 * - Overpayment beyond the balance due is rejected (no silent
 *   advance/credit). A credit adjustment can create a patient
 *   credit balance, shown separately.
 * - Void is only allowed before any payment. After payment,
 *   corrections are refund + adjustment entries; issued lines are
 *   immutable.
 * - Receptionist has no billing permission in the frozen role map,
 *   so invoice/receipt reads are 403 for receptionist. Billing sees
 *   prices and balances, never clinical notes or results.
 */

export const BILLING_READ_PERMISSIONS: Permission[] = [
  "billing.create",
  "payments.record",
  "reports.read",
  // A refund approver must be able to open the invoice to decide.
  "refunds.approve",
];

export function requireBillingPermission(
  principal: Principal,
  permissions: Permission[],
  facilityId?: string | null,
  options?: { impliedFacilityScope?: boolean },
): void {
  // impliedFacilityScope is only for org-level records (patient
  // notification preferences): a single-facility scoped grant then
  // applies without an explicit facilityId. Facility-partitioned
  // callers must pass the entity/query facilityId and leave this off.
  const ok = permissions.some((p) =>
    options?.impliedFacilityScope && facilityId == null
      ? principalHasPermissionInScope(principal, p)
      : principalHasPermission(principal, p, facilityId),
  );
  if (!ok) {
    throw new ClinicError(403, `missing permission: one of ${permissions.join(", ")}`);
  }
}

export interface ComputedLine {
  description: string;
  category: string;
  quantity: number;
  unitPriceMinor: number;
  lineTotalMinor: number;
  discountMinor: number;
  taxRateBps: number;
  taxMinor: number;
  serviceCatalogItemId: string | null;
  sourceType: string | null;
  sourceId: string | null;
}

/** Round half up with exact integer math (BigInt avoids float drift). */
export function taxForLine(taxableMinor: number, taxRateBps: number): number {
  if (taxableMinor <= 0 || taxRateBps <= 0) return 0;
  const tax = (BigInt(taxableMinor) * BigInt(taxRateBps) + 5000n) / 10000n;
  return Number(tax);
}

export function computeInvoiceTotals(
  lines: Array<{
    quantity: number;
    unitPriceMinor: number;
    discountMinor: number;
    taxRateBps: number;
  }>,
  invoiceDiscountMinor: number,
): {
  subtotalMinor: number;
  discountMinor: number;
  taxMinor: number;
  totalMinor: number;
  lineTaxMinor: number[];
} {
  let subtotal = 0;
  let lineDiscounts = 0;
  let tax = 0;
  const lineTaxMinor: number[] = [];
  for (const line of lines) {
    const lineTotal = line.quantity * line.unitPriceMinor;
    if (line.discountMinor > lineTotal) {
      throw new ClinicError(400, "line discount cannot exceed the line total");
    }
    const lineTax = taxForLine(lineTotal - line.discountMinor, line.taxRateBps);
    lineTaxMinor.push(lineTax);
    subtotal += lineTotal;
    lineDiscounts += line.discountMinor;
    tax += lineTax;
  }
  const discountMinor = lineDiscounts + invoiceDiscountMinor;
  const totalMinor = subtotal - discountMinor + tax;
  if (totalMinor < 0) {
    throw new ClinicError(400, "discount cannot exceed the invoice amount");
  }
  return { subtotalMinor: subtotal, discountMinor, taxMinor: tax, totalMinor, lineTaxMinor };
}

export function invoiceBalanceMinor(invoice: InvoiceRecord): number {
  return invoice.totalMinor + invoice.adjustmentMinor - invoice.paidMinor;
}

export function deriveInvoiceStatus(
  invoice: InvoiceRecord,
  grossPaidMinor: number,
  approvedRefundMinor: number,
): InvoiceRecord["status"] {
  if (invoice.status === "draft" || invoice.status === "void") return invoice.status;
  const balance = invoiceBalanceMinor(invoice);
  if (balance <= 0) {
    return approvedRefundMinor > 0 && invoice.paidMinor === 0 && grossPaidMinor > 0
      ? "refunded"
      : "paid";
  }
  return invoice.paidMinor > 0 ? "partially_paid" : "issued";
}

export class BillingService {
  constructor(private readonly store: ClinicStore) {}

  private async audit(
    tx: ClinicStore,
    principal: Principal,
    facilityId: string | null,
    action: string,
    entityType: string,
    entityId: string,
    after: Record<string, unknown>,
    meta: RequestMeta,
  ): Promise<void> {
    await auditClinical(tx, principal, { facilityId, action, entityType, entityId, after }, meta);
  }

  private publicCatalog(item: ServiceCatalogRecord): Record<string, unknown> {
    return { ...item };
  }

  private publicLine(item: InvoiceItemRecord): Record<string, unknown> {
    return { ...item };
  }

  private publicPayment(payment: PaymentRecord): Record<string, unknown> {
    return { ...payment };
  }

  private publicRefund(refund: RefundRecord): Record<string, unknown> {
    return { ...refund };
  }

  async publicInvoice(
    tx: ClinicStore,
    invoice: InvoiceRecord,
    includeLines = true,
  ): Promise<Record<string, unknown>> {
    const [patient, lines, payments, refunds, adjustments] = await Promise.all([
      tx.findPatient(invoice.organizationId, invoice.patientId),
      includeLines ? tx.listInvoiceItems(invoice.organizationId, invoice.id) : Promise.resolve([]),
      tx.listPayments(invoice.organizationId, invoice.id),
      tx.listRefunds(invoice.organizationId, invoice.id),
      tx.listInvoiceAdjustments(invoice.organizationId, invoice.id),
    ]);
    const balance = invoiceBalanceMinor(invoice);
    return {
      id: invoice.id,
      facilityId: invoice.facilityId,
      patientId: invoice.patientId,
      patientName: patient?.fullName ?? null,
      patientNumber: patient?.patientNumber ?? null,
      encounterId: invoice.encounterId,
      appointmentId: invoice.appointmentId,
      practitionerId: invoice.practitionerId,
      invoiceNumber: invoice.invoiceNumber,
      status: invoice.status,
      currency: invoice.currency,
      subtotalMinor: invoice.subtotalMinor,
      discountMinor: invoice.discountMinor,
      taxMinor: invoice.taxMinor,
      totalMinor: invoice.totalMinor,
      adjustmentMinor: invoice.adjustmentMinor,
      paidMinor: invoice.paidMinor,
      balanceMinor: balance,
      balanceDueMinor: Math.max(balance, 0),
      creditBalanceMinor: Math.max(-balance, 0),
      issuedAt: invoice.issuedAt,
      dueAt: invoice.dueAt,
      voidReason: invoice.voidReason,
      version: invoice.version,
      lines: lines.map((line) => this.publicLine(line)),
      payments: payments.map((payment) => this.publicPayment(payment)),
      refunds: refunds.map((refund) => this.publicRefund(refund)),
      adjustments,
      createdAt: invoice.createdAt,
      updatedAt: invoice.updatedAt,
    };
  }

  /* Service catalog ------------------------------------------------ */

  async createCatalogItem(
    principal: Principal,
    input: ServiceCatalogCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["billing.create"], input.facilityId ?? null);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      if (
        input.facilityId &&
        !(await tx.findFacility(principal.organizationId, input.facilityId))
      ) {
        throw new ClinicError(404, "facility not found");
      }
      if (input.diagnosticCatalogItemId) {
        const diagnostic = await tx.findDiagnosticCatalogItem(
          principal.organizationId,
          input.diagnosticCatalogItemId,
        );
        if (!diagnostic) throw new ClinicError(404, "diagnostic catalog item not found");
      }
      const now = new Date();
      const item: ServiceCatalogRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: input.facilityId ?? null,
        code: input.code.toUpperCase(),
        name: input.name,
        category: input.category,
        priceMinor: input.priceMinor,
        currency: input.currency,
        taxRateBps: input.taxRateBps,
        diagnosticCatalogItemId: input.diagnosticCatalogItemId ?? null,
        status: input.status,
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      try {
        await tx.createServiceCatalogItem(item);
      } catch (error) {
        if (error instanceof ClinicStoreConflict) {
          throw new ClinicError(409, error.message, { code: "service_code_exists" });
        }
        throw error;
      }
      await this.audit(
        tx,
        principal,
        item.facilityId,
        "billing.service_catalog.created",
        "service_catalog_item",
        item.id,
        { code: item.code, category: item.category, priceMinor: item.priceMinor },
        meta,
      );
      return this.publicCatalog(item);
    });
  }

  async listCatalogItems(
    principal: Principal,
    input: ServiceCatalogListQuery,
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, BILLING_READ_PERMISSIONS, input.facilityId ?? null);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const items = await tx.listServiceCatalogItems({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        category: input.category,
        status: input.status,
        query: input.query,
      });
      return { items: items.map((item) => this.publicCatalog(item)), total: items.length };
    });
  }

  async updateCatalogItem(
    principal: Principal,
    itemId: string,
    input: ServiceCatalogUpdateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const existing = await tx.findServiceCatalogItem(principal.organizationId, itemId);
      if (!existing) throw new ClinicError(404, "service catalog item not found");
      requireBillingPermission(principal, ["billing.create"], existing.facilityId);
      if (input.diagnosticCatalogItemId) {
        const diagnostic = await tx.findDiagnosticCatalogItem(
          principal.organizationId,
          input.diagnosticCatalogItemId,
        );
        if (!diagnostic) throw new ClinicError(404, "diagnostic catalog item not found");
      }
      const { version, ...patch } = input;
      const updated = await tx.updateServiceCatalogItem(
        principal.organizationId,
        itemId,
        version,
        patch,
      );
      if (!updated) {
        throw new ClinicError(409, "service catalog item was changed; reload and retry", {
          code: "version_conflict",
        });
      }
      await this.audit(
        tx,
        principal,
        updated.facilityId,
        "billing.service_catalog.updated",
        "service_catalog_item",
        updated.id,
        { code: updated.code, priceMinor: updated.priceMinor, status: updated.status },
        meta,
      );
      return this.publicCatalog(updated);
    });
  }

  /* Invoices ------------------------------------------------------- */

  private async resolveManualLines(
    tx: ClinicStore,
    principal: Principal,
    facilityId: string,
    currency: string,
    lines: InvoiceLineInput[],
  ): Promise<ComputedLine[]> {
    const resolved: ComputedLine[] = [];
    for (const line of lines) {
      if (line.serviceCatalogItemId) {
        const catalog = await tx.findServiceCatalogItem(
          principal.organizationId,
          line.serviceCatalogItemId,
        );
        if (!catalog) throw new ClinicError(404, "service catalog item not found");
        if (catalog.status !== "active") {
          throw new ClinicError(400, `service ${catalog.code} is inactive`);
        }
        if (catalog.facilityId && catalog.facilityId !== facilityId) {
          throw new ClinicError(400, `service ${catalog.code} belongs to another facility`);
        }
        if (catalog.currency !== currency) {
          throw new ClinicError(400, `service ${catalog.code} currency does not match invoice`);
        }
        resolved.push({
          description: line.description ?? catalog.name,
          category: line.category ?? catalog.category,
          quantity: line.quantity,
          unitPriceMinor: line.unitPriceMinor ?? catalog.priceMinor,
          lineTotalMinor: line.quantity * (line.unitPriceMinor ?? catalog.priceMinor),
          discountMinor: line.discountMinor,
          taxRateBps: line.taxRateBps ?? catalog.taxRateBps,
          taxMinor: 0,
          serviceCatalogItemId: catalog.id,
          sourceType: null,
          sourceId: null,
        });
      } else {
        if (!line.description || line.unitPriceMinor === undefined) {
          throw new ClinicError(400, "ad-hoc invoice lines need a description and unitPriceMinor");
        }
        resolved.push({
          description: line.description,
          category: line.category ?? "other",
          quantity: line.quantity,
          unitPriceMinor: line.unitPriceMinor,
          lineTotalMinor: line.quantity * line.unitPriceMinor,
          discountMinor: line.discountMinor,
          taxRateBps: line.taxRateBps ?? 0,
          taxMinor: 0,
          serviceCatalogItemId: null,
          sourceType: null,
          sourceId: null,
        });
      }
    }
    return resolved;
  }

  private buildItems(
    organizationId: string,
    invoiceId: string,
    currency: string,
    lines: ComputedLine[],
    lineTaxMinor: number[],
    startOrder = 0,
  ): InvoiceItemRecord[] {
    const now = new Date();
    return lines.map((line, index) => ({
      id: randomUUID(),
      organizationId,
      invoiceId,
      serviceCatalogItemId: line.serviceCatalogItemId,
      description: line.description,
      category: line.category,
      quantity: line.quantity,
      unitPriceMinor: line.unitPriceMinor,
      lineTotalMinor: line.lineTotalMinor,
      discountMinor: line.discountMinor,
      taxRateBps: line.taxRateBps,
      taxMinor: lineTaxMinor[index] ?? 0,
      currency,
      sourceType: line.sourceType,
      sourceId: line.sourceId,
      sortOrder: startOrder + index,
      createdAt: now,
    }));
  }

  async createInvoice(
    principal: Principal,
    input: InvoiceCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["billing.create"], input.facilityId);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const org = await tx.findOrganization(principal.organizationId);
      const currency = input.currency ?? org?.defaultCurrency ?? "BDT";
      const facility = await tx.findFacility(principal.organizationId, input.facilityId);
      if (!facility) throw new ClinicError(404, "facility not found");
      const patient = await tx.findPatient(principal.organizationId, input.patientId);
      if (!patient) throw new ClinicError(404, "patient not found");

      const encounterId = input.encounterId ?? null;
      let appointmentId = input.appointmentId ?? null;
      let practitionerId: string | null = null;
      let encounter = null;
      if (encounterId) {
        encounter = await tx.findEncounter(principal.organizationId, encounterId);
        if (!encounter) throw new ClinicError(404, "encounter not found");
        if (encounter.patientId !== input.patientId || encounter.facilityId !== input.facilityId) {
          throw new ClinicError(400, "encounter does not belong to this patient/facility");
        }
        practitionerId = encounter.practitionerId;
        appointmentId = appointmentId ?? encounter.appointmentId;
      }
      if (appointmentId) {
        const appointment = await tx.findAppointment(principal.organizationId, appointmentId);
        if (!appointment) throw new ClinicError(404, "appointment not found");
        if (
          appointment.patientId !== input.patientId ||
          appointment.facilityId !== input.facilityId
        ) {
          throw new ClinicError(400, "appointment does not belong to this patient/facility");
        }
        practitionerId = practitionerId ?? appointment.practitionerId;
      }
      if ((input.includeConsultationCharge || input.includeDiagnosticCharges) && !encounter) {
        throw new ClinicError(
          400,
          "encounterId is required to pull consultation/diagnostic charges",
        );
      }

      const lines = await this.resolveManualLines(
        tx,
        principal,
        input.facilityId,
        currency,
        input.lines,
      );

      if (input.includeConsultationCharge && encounter) {
        const existing = await tx.findInvoiceItemBySource(
          principal.organizationId,
          "encounter_consultation",
          encounter.id,
        );
        if (existing) {
          throw new ClinicError(409, "consultation charge already billed", {
            code: "charge_already_billed",
            invoiceId: existing.invoiceId,
          });
        }
        const practitioner = await tx.findPractitioner(
          principal.organizationId,
          encounter.practitionerId,
        );
        if (!practitioner) throw new ClinicError(404, "practitioner not found");
        if (practitioner.consultationFeeMinor === null) {
          throw new ClinicError(400, "practitioner has no consultation fee set");
        }
        const feeCurrency = practitioner.consultationFeeCurrency ?? currency;
        if (feeCurrency !== currency) {
          throw new ClinicError(400, "consultation fee currency does not match invoice");
        }
        lines.push({
          description: `Consultation — ${practitioner.fullName}`,
          category: "consultation",
          quantity: 1,
          unitPriceMinor: practitioner.consultationFeeMinor,
          lineTotalMinor: practitioner.consultationFeeMinor,
          discountMinor: 0,
          taxRateBps: 0,
          taxMinor: 0,
          serviceCatalogItemId: null,
          sourceType: "encounter_consultation",
          sourceId: encounter.id,
        });
      }

      if (input.includeDiagnosticCharges && encounter) {
        const orders = await tx.listDiagnosticOrders({
          organizationId: principal.organizationId,
          encounterId: encounter.id,
        });
        for (const order of orders) {
          const items = await tx.listDiagnosticOrderItems(principal.organizationId, order.id);
          for (const item of items) {
            if (item.status === "cancelled") continue;
            const billed = await tx.findInvoiceItemBySource(
              principal.organizationId,
              "diagnostic_order_item",
              item.id,
            );
            if (billed) continue;
            if (item.currency !== currency) {
              throw new ClinicError(400, "diagnostic charge currency does not match invoice");
            }
            const catalog = await tx.findDiagnosticCatalogItem(
              principal.organizationId,
              item.catalogItemId,
            );
            lines.push({
              description: catalog?.name ?? "Diagnostic test",
              category: "diagnostic",
              quantity: 1,
              unitPriceMinor: item.priceMinor,
              lineTotalMinor: item.priceMinor,
              discountMinor: 0,
              taxRateBps: 0,
              taxMinor: 0,
              serviceCatalogItemId: null,
              sourceType: "diagnostic_order_item",
              sourceId: item.id,
            });
          }
        }
      }

      if (input.issueImmediately && lines.length === 0) {
        throw new ClinicError(400, "an issued invoice needs at least one line");
      }
      const totals = computeInvoiceTotals(lines, input.discountMinor);
      const now = new Date();
      const invoiceId = randomUUID();
      const invoice: InvoiceRecord = {
        id: invoiceId,
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        patientId: input.patientId,
        encounterId,
        appointmentId,
        practitionerId,
        invoiceNumber: null,
        status: "draft",
        currency,
        subtotalMinor: totals.subtotalMinor,
        discountMinor: totals.discountMinor,
        taxMinor: totals.taxMinor,
        totalMinor: totals.totalMinor,
        adjustmentMinor: 0,
        paidMinor: 0,
        issuedAt: null,
        dueAt: input.dueAt ? new Date(input.dueAt) : null,
        voidReason: null,
        voidedAt: null,
        voidedByUserId: null,
        createdByUserId: principal.userId,
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      if (input.issueImmediately) {
        const value = await tx.allocateInvoiceNumberValue(principal.organizationId);
        invoice.invoiceNumber = `INV-${String(value).padStart(6, "0")}`;
        invoice.issuedAt = now;
        invoice.status = totals.totalMinor <= 0 ? "paid" : "issued";
      }
      const items = this.buildItems(
        principal.organizationId,
        invoiceId,
        currency,
        lines,
        totals.lineTaxMinor,
      );
      try {
        await tx.createInvoice(invoice, items);
      } catch (error) {
        if (error instanceof ClinicStoreConflict) {
          throw new ClinicError(409, error.message, { code: "charge_already_billed" });
        }
        throw error;
      }
      await this.audit(
        tx,
        principal,
        invoice.facilityId,
        input.issueImmediately ? "billing.invoice.issued" : "billing.invoice.created",
        "invoice",
        invoice.id,
        {
          invoiceNumber: invoice.invoiceNumber,
          totalMinor: invoice.totalMinor,
          currency,
          lineCount: lines.length,
        },
        meta,
      );
      return this.publicInvoice(tx, invoice);
    });
  }

  async listInvoices(
    principal: Principal,
    input: InvoiceListQuery,
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, BILLING_READ_PERMISSIONS, input.facilityId ?? null);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const result = await tx.listInvoices({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        patientId: input.patientId,
        status: input.status,
        page: input.page,
        pageSize: input.pageSize,
      });
      const items = [];
      for (const invoice of result.items) {
        items.push(await this.publicInvoice(tx, invoice, false));
      }
      return { items, total: result.total, page: input.page, pageSize: input.pageSize };
    });
  }

  private async loadInvoice(
    tx: ClinicStore,
    principal: Principal,
    invoiceId: string,
    permissions: Permission[],
  ): Promise<InvoiceRecord> {
    const invoice = await tx.findInvoice(principal.organizationId, invoiceId);
    if (!invoice) throw new ClinicError(404, "invoice not found");
    requireBillingPermission(principal, permissions, invoice.facilityId);
    return invoice;
  }

  async getInvoice(principal: Principal, invoiceId: string): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const invoice = await this.loadInvoice(tx, principal, invoiceId, BILLING_READ_PERMISSIONS);
      return this.publicInvoice(tx, invoice);
    });
  }

  async updateInvoiceDraft(
    principal: Principal,
    invoiceId: string,
    input: InvoiceUpdateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const invoice = await this.loadInvoice(tx, principal, invoiceId, ["billing.create"]);
      if (invoice.status !== "draft") {
        throw new ClinicError(409, "only a draft invoice can be edited", {
          code: "invoice_not_draft",
        });
      }
      const existingItems = await tx.listInvoiceItems(principal.organizationId, invoiceId);
      const sourceItems = existingItems.filter((item) => item.sourceId !== null);
      let items: InvoiceItemRecord[] | null = null;
      let totals = {
        subtotalMinor: invoice.subtotalMinor,
        discountMinor: invoice.discountMinor,
        taxMinor: invoice.taxMinor,
        totalMinor: invoice.totalMinor,
      };
      const invoiceDiscount =
        input.discountMinor ??
        invoice.discountMinor - existingItems.reduce((sum, item) => sum + item.discountMinor, 0);
      if (input.lines) {
        // Source-linked lines (consultation/diagnostics) are preserved;
        // provided lines replace only the manual lines.
        const manual = await this.resolveManualLines(
          tx,
          principal,
          invoice.facilityId,
          invoice.currency,
          input.lines,
        );
        const kept: ComputedLine[] = sourceItems.map((item) => ({
          description: item.description,
          category: item.category,
          quantity: item.quantity,
          unitPriceMinor: item.unitPriceMinor,
          lineTotalMinor: item.lineTotalMinor,
          discountMinor: item.discountMinor,
          taxRateBps: item.taxRateBps,
          taxMinor: item.taxMinor,
          serviceCatalogItemId: item.serviceCatalogItemId,
          sourceType: item.sourceType,
          sourceId: item.sourceId,
        }));
        const all = [...kept, ...manual];
        const computed = computeInvoiceTotals(all, invoiceDiscount);
        totals = computed;
        items = this.buildItems(
          principal.organizationId,
          invoiceId,
          invoice.currency,
          all,
          computed.lineTaxMinor,
        );
        // Keep original ids for preserved source lines.
        for (let i = 0; i < sourceItems.length; i += 1) {
          items[i].id = sourceItems[i].id;
          items[i].createdAt = sourceItems[i].createdAt;
        }
      } else if (input.discountMinor !== undefined) {
        const computed = computeInvoiceTotals(
          existingItems.map((item) => ({
            quantity: item.quantity,
            unitPriceMinor: item.unitPriceMinor,
            discountMinor: item.discountMinor,
            taxRateBps: item.taxRateBps,
          })),
          invoiceDiscount,
        );
        totals = computed;
      }
      const updated = await tx.updateInvoiceDraft(
        principal.organizationId,
        invoiceId,
        input.version,
        {
          ...totals,
          dueAt:
            input.dueAt === undefined ? invoice.dueAt : input.dueAt ? new Date(input.dueAt) : null,
        },
        items,
      );
      if (!updated) {
        throw new ClinicError(409, "invoice was changed; reload and retry", {
          code: "version_conflict",
        });
      }
      await this.audit(
        tx,
        principal,
        invoice.facilityId,
        "billing.invoice.updated",
        "invoice",
        invoiceId,
        { totalMinor: updated.totalMinor },
        meta,
      );
      return this.publicInvoice(tx, updated);
    });
  }

  async issueInvoice(
    principal: Principal,
    invoiceId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const invoice = await this.loadInvoice(tx, principal, invoiceId, ["billing.create"]);
      if (invoice.status !== "draft") {
        throw new ClinicError(409, "only a draft invoice can be issued", {
          code: "invoice_not_draft",
        });
      }
      const items = await tx.listInvoiceItems(principal.organizationId, invoiceId);
      if (items.length === 0) {
        throw new ClinicError(400, "an issued invoice needs at least one line");
      }
      const value = await tx.allocateInvoiceNumberValue(principal.organizationId);
      const updated = await tx.updateInvoice(principal.organizationId, invoiceId, {
        invoiceNumber: `INV-${String(value).padStart(6, "0")}`,
        issuedAt: new Date(),
        status: invoice.totalMinor <= 0 ? "paid" : "issued",
      });
      if (!updated) throw new ClinicError(404, "invoice not found");
      await this.audit(
        tx,
        principal,
        invoice.facilityId,
        "billing.invoice.issued",
        "invoice",
        invoiceId,
        { invoiceNumber: updated.invoiceNumber, totalMinor: updated.totalMinor },
        meta,
      );
      return this.publicInvoice(tx, updated);
    });
  }

  async voidInvoice(
    principal: Principal,
    invoiceId: string,
    input: InvoiceVoidInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const invoice = await this.loadInvoice(tx, principal, invoiceId, ["billing.create"]);
      if (invoice.status === "void") {
        throw new ClinicError(409, "invoice is already void", { code: "invoice_void" });
      }
      const payments = await tx.listPayments(principal.organizationId, invoiceId);
      if (payments.length > 0) {
        throw new ClinicError(
          409,
          "an invoice with payments cannot be voided; use refund + adjustment",
          { code: "invoice_has_payments" },
        );
      }
      const items = await tx.listInvoiceItems(principal.organizationId, invoiceId);
      const releasedSources = items
        .filter((item) => item.sourceId)
        .map((item) => `${item.sourceType}:${item.sourceId}`);
      await tx.clearInvoiceItemSources(principal.organizationId, invoiceId);
      const updated = await tx.updateInvoice(principal.organizationId, invoiceId, {
        status: "void",
        voidReason: input.reason,
        voidedAt: new Date(),
        voidedByUserId: principal.userId,
      });
      if (!updated) throw new ClinicError(404, "invoice not found");
      await this.audit(
        tx,
        principal,
        invoice.facilityId,
        "billing.invoice.voided",
        "invoice",
        invoiceId,
        { reason: input.reason, releasedSources },
        meta,
      );
      return this.publicInvoice(tx, updated);
    });
  }

  async addAdjustment(
    principal: Principal,
    invoiceId: string,
    input: InvoiceAdjustmentInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const invoice = await this.loadInvoice(tx, principal, invoiceId, ["billing.create"]);
      if (invoice.status === "draft" || invoice.status === "void") {
        throw new ClinicError(409, "adjustments apply to issued invoices only", {
          code: "invoice_not_issued",
        });
      }
      const signed = input.kind === "debit" ? input.amountMinor : -input.amountMinor;
      const adjustmentMinor = invoice.adjustmentMinor + signed;
      if (invoice.totalMinor + adjustmentMinor < 0) {
        throw new ClinicError(400, "credit cannot exceed the invoice total");
      }
      const adjustment = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        invoiceId,
        kind: input.kind,
        amountMinor: input.amountMinor,
        currency: invoice.currency,
        reason: input.reason,
        createdByUserId: principal.userId,
        createdAt: new Date(),
      };
      await tx.createInvoiceAdjustment(adjustment);
      const payments = await tx.listPayments(principal.organizationId, invoiceId);
      const refunds = await tx.listRefunds(principal.organizationId, invoiceId);
      const gross = payments.reduce((sum, p) => sum + p.amountMinor, 0);
      const approvedRefunds = refunds
        .filter((r) => r.status === "approved")
        .reduce((sum, r) => sum + r.amountMinor, 0);
      const draft: InvoiceRecord = { ...invoice, adjustmentMinor };
      const updated = await tx.updateInvoice(principal.organizationId, invoiceId, {
        adjustmentMinor,
        status: deriveInvoiceStatus(draft, gross, approvedRefunds),
      });
      if (!updated) throw new ClinicError(404, "invoice not found");
      await this.audit(
        tx,
        principal,
        invoice.facilityId,
        "billing.invoice.adjusted",
        "invoice",
        invoiceId,
        { kind: input.kind, amountMinor: input.amountMinor, reason: input.reason },
        meta,
      );
      return this.publicInvoice(tx, updated);
    });
  }

  /* Payments ------------------------------------------------------- */

  private async recomputeInvoice(tx: ClinicStore, invoice: InvoiceRecord): Promise<InvoiceRecord> {
    const payments = await tx.listPayments(invoice.organizationId, invoice.id);
    const refunds = await tx.listRefunds(invoice.organizationId, invoice.id);
    const gross = payments.reduce((sum, p) => sum + p.amountMinor, 0);
    const approvedRefunds = refunds
      .filter((r) => r.status === "approved")
      .reduce((sum, r) => sum + r.amountMinor, 0);
    const paidMinor = gross - approvedRefunds;
    const draft: InvoiceRecord = { ...invoice, paidMinor };
    const updated = await tx.updateInvoice(invoice.organizationId, invoice.id, {
      paidMinor,
      status: deriveInvoiceStatus(draft, gross, approvedRefunds),
    });
    return updated ?? draft;
  }

  async recordPayment(
    principal: Principal,
    invoiceId: string,
    input: PaymentCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const invoice = await this.loadInvoice(tx, principal, invoiceId, ["payments.record"]);
      if (input.idempotencyKey) {
        const existing = await tx.findPaymentByIdempotencyKey(
          principal.organizationId,
          input.idempotencyKey,
        );
        if (existing) {
          if (existing.invoiceId !== invoiceId) {
            throw new ClinicError(409, "idempotency key already used for another invoice", {
              code: "idempotency_conflict",
            });
          }
          return {
            payment: this.publicPayment(existing),
            invoice: await this.publicInvoice(tx, invoice),
            idempotentReplay: true,
          };
        }
      }
      if (invoice.status === "draft" || invoice.status === "void") {
        throw new ClinicError(409, "payments apply to issued invoices only", {
          code: "invoice_not_issued",
        });
      }
      const balance = invoiceBalanceMinor(invoice);
      if (input.amountMinor > balance) {
        throw new ClinicError(409, "payment exceeds the balance due", {
          code: "overpayment",
          balanceDueMinor: Math.max(balance, 0),
        });
      }
      const now = new Date();
      const payment: PaymentRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: invoice.facilityId,
        invoiceId,
        patientId: invoice.patientId,
        method: input.method,
        amountMinor: input.amountMinor,
        currency: invoice.currency,
        reference: input.reference ?? null,
        idempotencyKey: input.idempotencyKey ?? null,
        receivedByUserId: principal.userId,
        receivedAt: now,
        createdAt: now,
      };
      try {
        await tx.createPayment(payment);
      } catch (error) {
        if (error instanceof ClinicStoreConflict && input.idempotencyKey) {
          const existing = await tx.findPaymentByIdempotencyKey(
            principal.organizationId,
            input.idempotencyKey,
          );
          if (existing) {
            return {
              payment: this.publicPayment(existing),
              invoice: await this.publicInvoice(tx, invoice),
              idempotentReplay: true,
            };
          }
        }
        throw error;
      }
      const updated = await this.recomputeInvoice(tx, invoice);
      await this.audit(
        tx,
        principal,
        invoice.facilityId,
        "billing.payment.recorded",
        "payment",
        payment.id,
        {
          invoiceId,
          invoiceNumber: invoice.invoiceNumber,
          method: input.method,
          amountMinor: input.amountMinor,
          balanceDueMinor: Math.max(invoiceBalanceMinor(updated), 0),
        },
        meta,
      );
      // Queue a generic payment-receipt notification (no clinical
      // detail). Delivery + opt-out suppression happen in Phase 7
      // notification processing.
      const patient = await tx.findPatient(principal.organizationId, invoice.patientId);
      const channel = patient?.phone ? "sms" : patient?.email ? "email" : "in_app";
      await tx.createNotificationFull({
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: invoice.facilityId,
        recipientUserId: null,
        patientId: invoice.patientId,
        appointmentId: invoice.appointmentId,
        channel,
        status: "pending",
        templateCode: "payment_receipt",
        title: "Payment received",
        body: `Your payment for invoice ${invoice.invoiceNumber ?? ""} has been received. Thank you.`,
        payload: { invoiceId, paymentId: payment.id },
        scheduledAt: null,
        dedupeKey: `payment-receipt:${payment.id}`,
        attemptCount: 0,
        maxAttempts: 5,
        nextAttemptAt: null,
        lastAttemptAt: null,
        deliveredAt: null,
        failureReason: null,
        recipientAddress:
          channel === "sms"
            ? (patient?.phone ?? null)
            : channel === "email"
              ? (patient?.email ?? null)
              : null,
        critical: false,
        sentAt: null,
        readAt: null,
        readByUserId: null,
        createdAt: now,
        updatedAt: now,
      });
      return {
        payment: this.publicPayment(payment),
        invoice: await this.publicInvoice(tx, updated),
        idempotentReplay: false,
      };
    });
  }

  /* Refunds -------------------------------------------------------- */

  async requestRefund(
    principal: Principal,
    invoiceId: string,
    input: RefundRequestInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const invoice = await this.loadInvoice(tx, principal, invoiceId, [
        "payments.record",
        "billing.create",
      ]);
      if (input.idempotencyKey) {
        const existing = await tx.findRefundByIdempotencyKey(
          principal.organizationId,
          input.idempotencyKey,
        );
        if (existing) {
          if (existing.invoiceId !== invoiceId) {
            throw new ClinicError(409, "idempotency key already used for another invoice", {
              code: "idempotency_conflict",
            });
          }
          return { refund: this.publicRefund(existing), idempotentReplay: true };
        }
      }
      const payments = await tx.listPayments(principal.organizationId, invoiceId);
      const refunds = await tx.listRefunds(principal.organizationId, invoiceId);
      const gross = payments.reduce((sum, p) => sum + p.amountMinor, 0);
      const approved = refunds
        .filter((r) => r.status === "approved")
        .reduce((sum, r) => sum + r.amountMinor, 0);
      const pending = refunds
        .filter((r) => r.status === "requested")
        .reduce((sum, r) => sum + r.amountMinor, 0);
      const refundable = gross - approved - pending;
      if (input.amountMinor > refundable) {
        throw new ClinicError(409, "refund exceeds the refundable paid amount", {
          code: "refund_exceeds_paid",
          refundableMinor: Math.max(refundable, 0),
        });
      }
      if (input.paymentId) {
        const payment = payments.find((p) => p.id === input.paymentId);
        if (!payment) throw new ClinicError(404, "payment not found on this invoice");
        const againstPayment = refunds
          .filter((r) => r.paymentId === input.paymentId && r.status !== "rejected")
          .reduce((sum, r) => sum + r.amountMinor, 0);
        if (input.amountMinor > payment.amountMinor - againstPayment) {
          throw new ClinicError(409, "refund exceeds the selected payment", {
            code: "refund_exceeds_paid",
          });
        }
      }
      const now = new Date();
      const refund: RefundRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: invoice.facilityId,
        paymentId: input.paymentId ?? null,
        invoiceId,
        amountMinor: input.amountMinor,
        currency: invoice.currency,
        reason: input.reason,
        status: "requested",
        method: input.method,
        returnReference: input.returnReference ?? null,
        requestedByUserId: principal.userId,
        requestedAt: now,
        approvedByUserId: null,
        decidedAt: null,
        decisionNote: null,
        refundedAt: null,
        idempotencyKey: input.idempotencyKey ?? null,
        version: 1,
        createdAt: now,
        updatedAt: now,
      };
      try {
        await tx.createRefund(refund);
      } catch (error) {
        if (error instanceof ClinicStoreConflict && input.idempotencyKey) {
          const existing = await tx.findRefundByIdempotencyKey(
            principal.organizationId,
            input.idempotencyKey,
          );
          if (existing) return { refund: this.publicRefund(existing), idempotentReplay: true };
        }
        throw error;
      }
      await this.audit(
        tx,
        principal,
        invoice.facilityId,
        "billing.refund.requested",
        "refund",
        refund.id,
        { invoiceId, amountMinor: input.amountMinor, reason: input.reason },
        meta,
      );
      return { refund: this.publicRefund(refund), idempotentReplay: false };
    });
  }

  async listRefunds(principal: Principal, invoiceId: string): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.loadInvoice(tx, principal, invoiceId, BILLING_READ_PERMISSIONS);
      const refunds = await tx.listRefunds(principal.organizationId, invoiceId);
      return { items: refunds.map((refund) => this.publicRefund(refund)), total: refunds.length };
    });
  }

  private async decideRefund(
    principal: Principal,
    refundId: string,
    approve: boolean,
    input: RefundDecisionInput,
    meta: RequestMeta,
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const refund = await tx.findRefund(principal.organizationId, refundId);
      if (!refund) throw new ClinicError(404, "refund not found");
      requireBillingPermission(principal, ["refunds.approve"], refund.facilityId);
      if (refund.status !== "requested") {
        throw new ClinicError(409, "refund has already been decided", {
          code: "refund_decided",
        });
      }
      if (refund.requestedByUserId === principal.userId) {
        throw new ClinicError(403, "the requester cannot approve their own refund", {
          code: "refund_self_approval",
        });
      }
      const invoice = await tx.findInvoice(principal.organizationId, refund.invoiceId);
      if (!invoice) throw new ClinicError(404, "invoice not found");
      if (approve) {
        const payments = await tx.listPayments(principal.organizationId, refund.invoiceId);
        const refunds = await tx.listRefunds(principal.organizationId, refund.invoiceId);
        const gross = payments.reduce((sum, p) => sum + p.amountMinor, 0);
        const approved = refunds
          .filter((r) => r.status === "approved")
          .reduce((sum, r) => sum + r.amountMinor, 0);
        if (refund.amountMinor > gross - approved) {
          throw new ClinicError(409, "refund exceeds the refundable paid amount", {
            code: "refund_exceeds_paid",
          });
        }
      }
      const now = new Date();
      const updated = await tx.updateRefund(principal.organizationId, refundId, {
        status: approve ? "approved" : "rejected",
        approvedByUserId: approve ? principal.userId : null,
        decidedAt: now,
        decisionNote: input.note ?? null,
        returnReference: input.returnReference ?? refund.returnReference,
        refundedAt: approve ? now : null,
      });
      if (!updated) throw new ClinicError(404, "refund not found");
      const recomputed = approve ? await this.recomputeInvoice(tx, invoice) : invoice;
      await this.audit(
        tx,
        principal,
        refund.facilityId,
        approve ? "billing.refund.approved" : "billing.refund.rejected",
        "refund",
        refundId,
        {
          invoiceId: refund.invoiceId,
          amountMinor: refund.amountMinor,
          requestedByUserId: refund.requestedByUserId,
        },
        meta,
      );
      return {
        refund: this.publicRefund(updated),
        invoice: await this.publicInvoice(tx, recomputed),
      };
    });
  }

  approveRefund(
    principal: Principal,
    refundId: string,
    input: RefundDecisionInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.decideRefund(principal, refundId, true, input, meta);
  }

  rejectRefund(
    principal: Principal,
    refundId: string,
    input: RefundDecisionInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.decideRefund(principal, refundId, false, input, meta);
  }

  /* Receipt -------------------------------------------------------- */

  async receiptData(principal: Principal, invoiceId: string): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const invoice = await this.loadInvoice(tx, principal, invoiceId, BILLING_READ_PERMISSIONS);
      const [org, facility, patient, lines, payments, refunds, adjustments] = await Promise.all([
        tx.findOrganization(principal.organizationId),
        tx.findFacility(principal.organizationId, invoice.facilityId),
        tx.findPatient(principal.organizationId, invoice.patientId),
        tx.listInvoiceItems(principal.organizationId, invoiceId),
        tx.listPayments(principal.organizationId, invoiceId),
        tx.listRefunds(principal.organizationId, invoiceId),
        tx.listInvoiceAdjustments(principal.organizationId, invoiceId),
      ]);
      const balance = invoiceBalanceMinor(invoice);
      return {
        clinic: {
          organizationName: org?.name ?? null,
          facilityName: facility?.name ?? null,
          addressLine: facility?.addressLine ?? null,
          city: facility?.city ?? null,
          phone: facility?.phone ?? null,
          timezone: facility?.timezone ?? org?.timezone ?? null,
        },
        patient: {
          name: patient?.fullName ?? null,
          patientNumber: patient?.patientNumber ?? null,
          phone: patient?.phone ?? null,
        },
        invoice: {
          id: invoice.id,
          invoiceNumber: invoice.invoiceNumber,
          status: invoice.status,
          currency: invoice.currency,
          issuedAt: invoice.issuedAt,
          dueAt: invoice.dueAt,
          subtotalMinor: invoice.subtotalMinor,
          discountMinor: invoice.discountMinor,
          taxMinor: invoice.taxMinor,
          totalMinor: invoice.totalMinor,
          adjustmentMinor: invoice.adjustmentMinor,
          paidMinor: invoice.paidMinor,
          balanceDueMinor: Math.max(balance, 0),
          creditBalanceMinor: Math.max(-balance, 0),
          paidStamp: balance <= 0 && invoice.status !== "draft" && invoice.status !== "void",
        },
        lines: lines.map((line) => this.publicLine(line)),
        payments: payments.map((payment) => this.publicPayment(payment)),
        refunds: refunds
          .filter((refund) => refund.status === "approved")
          .map((refund) => this.publicRefund(refund)),
        adjustments,
        generatedAt: new Date(),
      };
    });
  }
}

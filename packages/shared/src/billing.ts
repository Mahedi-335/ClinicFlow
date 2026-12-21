import { z } from "zod";

/**
 * Phase 7 schemas: billing, notifications, reports, audit.
 *
 * Money rules: integer minor units only, currency explicit, and the
 * server calculates every total. Client-sent totals are not part of
 * any schema, so they can never influence an invoice. Payments and
 * approved refunds are append-only ledger entries.
 */

const uuid = z.string().uuid();
const dateOnly = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, "date must be YYYY-MM-DD")
  .refine((value) => !Number.isNaN(Date.parse(`${value}T00:00:00Z`)), "invalid date");
const optionalText = (max: number) => z.string().trim().max(max).nullable().optional();
const minor = z.number().int().min(0).max(1_000_000_000_000);
const currency = z.string().trim().length(3).toUpperCase();
const page = z.coerce.number().int().min(1).default(1);
const pageSize = z.coerce.number().int().min(1).max(100).default(20);

export const SERVICE_CATEGORIES = ["consultation", "procedure", "diagnostic", "other"] as const;
export type ServiceCategory = (typeof SERVICE_CATEGORIES)[number];

export const PAYMENT_METHODS = [
  "cash",
  "card",
  "bank_transfer",
  "mobile_banking",
  "other_local",
  "other",
] as const;
export type PaymentMethod = (typeof PAYMENT_METHODS)[number];

export const INVOICE_STATUSES = [
  "draft",
  "issued",
  "partially_paid",
  "paid",
  "void",
  "refunded",
] as const;
export type InvoiceStatus = (typeof INVOICE_STATUSES)[number];

export const NOTIFICATION_CHANNELS = ["in_app", "sms", "email", "push"] as const;
export type NotificationChannel = (typeof NOTIFICATION_CHANNELS)[number];

export const NOTIFICATION_TEMPLATES = [
  "appointment_reminder",
  "queue_called",
  "result_ready",
  "payment_receipt",
  "diagnostic_result_critical",
] as const;
export type NotificationTemplate = (typeof NOTIFICATION_TEMPLATES)[number];

export const REPORT_TYPES = ["revenue", "no_show", "workload", "queue_wait", "audit"] as const;
export type ReportType = (typeof REPORT_TYPES)[number];

/* Service catalog -------------------------------------------------- */

export const serviceCatalogCreateSchema = z.object({
  facilityId: uuid.nullable().optional(),
  code: z.string().trim().min(1).max(64),
  name: z.string().trim().min(1).max(200),
  category: z.enum(SERVICE_CATEGORIES),
  priceMinor: minor,
  currency,
  /** Tax rate in basis points: 500 = 5.00%. */
  taxRateBps: z.number().int().min(0).max(10_000).default(0),
  diagnosticCatalogItemId: uuid.nullable().optional(),
  status: z.enum(["active", "inactive"]).default("active"),
});
export type ServiceCatalogCreateInput = z.infer<typeof serviceCatalogCreateSchema>;

export const serviceCatalogUpdateSchema = z.object({
  version: z.number().int().min(1),
  name: z.string().trim().min(1).max(200).optional(),
  category: z.enum(SERVICE_CATEGORIES).optional(),
  priceMinor: minor.optional(),
  currency: currency.optional(),
  taxRateBps: z.number().int().min(0).max(10_000).optional(),
  diagnosticCatalogItemId: uuid.nullable().optional(),
  status: z.enum(["active", "inactive"]).optional(),
});
export type ServiceCatalogUpdateInput = z.infer<typeof serviceCatalogUpdateSchema>;

export const serviceCatalogListQuerySchema = z.object({
  facilityId: uuid.optional(),
  category: z.enum(SERVICE_CATEGORIES).optional(),
  status: z.enum(["active", "inactive"]).optional(),
  query: z.string().trim().max(200).optional(),
});
export type ServiceCatalogListQuery = z.infer<typeof serviceCatalogListQuerySchema>;

/* Invoices --------------------------------------------------------- */

export const invoiceLineInputSchema = z.object({
  serviceCatalogItemId: uuid.optional(),
  description: z.string().trim().min(1).max(300).optional(),
  category: z.enum(SERVICE_CATEGORIES).optional(),
  quantity: z.number().int().min(1).max(10_000).default(1),
  /** Required for ad-hoc lines; catalog lines default to catalog price. */
  unitPriceMinor: minor.optional(),
  discountMinor: minor.default(0),
  taxRateBps: z.number().int().min(0).max(10_000).optional(),
});
export type InvoiceLineInput = z.infer<typeof invoiceLineInputSchema>;

export const invoiceCreateSchema = z.object({
  facilityId: uuid,
  patientId: uuid,
  encounterId: uuid.optional(),
  appointmentId: uuid.optional(),
  currency: currency.optional(),
  /** Post-tax invoice-level discount in minor units. */
  discountMinor: minor.default(0),
  dueAt: z.string().datetime().nullable().optional(),
  lines: z.array(invoiceLineInputSchema).max(200).default([]),
  /** Pull the practitioner's consultation fee for the encounter. */
  includeConsultationCharge: z.boolean().default(false),
  /** Pull unbilled diagnostic order items for the encounter. */
  includeDiagnosticCharges: z.boolean().default(false),
  issueImmediately: z.boolean().default(false),
});
export type InvoiceCreateInput = z.infer<typeof invoiceCreateSchema>;

export const invoiceUpdateSchema = z.object({
  version: z.number().int().min(1),
  discountMinor: minor.optional(),
  dueAt: z.string().datetime().nullable().optional(),
  lines: z.array(invoiceLineInputSchema).max(200).optional(),
});
export type InvoiceUpdateInput = z.infer<typeof invoiceUpdateSchema>;

export const invoiceListQuerySchema = z.object({
  facilityId: uuid.optional(),
  patientId: uuid.optional(),
  status: z.enum(INVOICE_STATUSES).optional(),
  page,
  pageSize,
});
export type InvoiceListQuery = z.infer<typeof invoiceListQuerySchema>;

export const invoiceVoidSchema = z.object({
  reason: z.string().trim().min(1).max(500),
});
export type InvoiceVoidInput = z.infer<typeof invoiceVoidSchema>;

export const invoiceAdjustmentSchema = z.object({
  kind: z.enum(["credit", "debit", "write_off"]),
  amountMinor: z.number().int().min(1).max(1_000_000_000_000),
  reason: z.string().trim().min(1).max(500),
});
export type InvoiceAdjustmentInput = z.infer<typeof invoiceAdjustmentSchema>;

/* Payments and refunds --------------------------------------------- */

export const paymentCreateSchema = z.object({
  method: z.enum(PAYMENT_METHODS),
  amountMinor: z.number().int().min(1).max(1_000_000_000_000),
  reference: optionalText(200),
  idempotencyKey: z.string().trim().min(1).max(200).optional(),
});
export type PaymentCreateInput = z.infer<typeof paymentCreateSchema>;

export const refundRequestSchema = z.object({
  paymentId: uuid.optional(),
  amountMinor: z.number().int().min(1).max(1_000_000_000_000),
  reason: z.string().trim().min(1).max(500),
  method: z.enum(PAYMENT_METHODS).default("cash"),
  returnReference: optionalText(200),
  idempotencyKey: z.string().trim().min(1).max(200).optional(),
});
export type RefundRequestInput = z.infer<typeof refundRequestSchema>;

export const refundDecisionSchema = z.object({
  note: optionalText(500),
  returnReference: optionalText(200),
});
export type RefundDecisionInput = z.infer<typeof refundDecisionSchema>;

/* Notifications ---------------------------------------------------- */

export const notificationCreateSchema = z.object({
  facilityId: uuid.optional(),
  patientId: uuid.optional(),
  recipientUserId: uuid.optional(),
  channel: z.enum(NOTIFICATION_CHANNELS),
  templateCode: z.enum(NOTIFICATION_TEMPLATES),
  /** Template variables; clinical detail is never put in SMS/email. */
  variables: z.record(z.string(), z.string().max(200)).default({}),
  scheduledAt: z.string().datetime().optional(),
  critical: z.boolean().default(false),
  dedupeKey: z.string().trim().min(1).max(200).optional(),
});
export type NotificationCreateInput = z.infer<typeof notificationCreateSchema>;

export const notificationListQuerySchema = z.object({
  facilityId: uuid.optional(),
  patientId: uuid.optional(),
  channel: z.enum(NOTIFICATION_CHANNELS).optional(),
  status: z
    .enum([
      "pending",
      "scheduled",
      "sent",
      "delivered",
      "failed",
      "suppressed",
      "cancelled",
      "read",
    ])
    .optional(),
  templateCode: z.string().trim().max(100).optional(),
  page,
  pageSize,
});
export type NotificationListQuery = z.infer<typeof notificationListQuerySchema>;

export const notificationProcessSchema = z.object({
  /** Process notifications due at or before this instant (default now). */
  asOf: z.string().datetime().optional(),
  limit: z.number().int().min(1).max(500).default(100),
});
export type NotificationProcessInput = z.infer<typeof notificationProcessSchema>;

export const notificationPreferenceSchema = z.object({
  channel: z.enum(NOTIFICATION_CHANNELS),
  optedOut: z.boolean(),
});
export type NotificationPreferenceInput = z.infer<typeof notificationPreferenceSchema>;

/* Dashboard, reports, exports, audit ------------------------------- */

export const dashboardQuerySchema = z.object({
  facilityId: uuid,
  /** Facility-local date; defaults to today in the facility timezone. */
  date: dateOnly.optional(),
});
export type DashboardQuery = z.infer<typeof dashboardQuerySchema>;

export const reportQuerySchema = z.object({
  facilityId: uuid.optional(),
  from: dateOnly,
  to: dateOnly,
  practitionerId: uuid.optional(),
});
export type ReportQuery = z.infer<typeof reportQuerySchema>;

export const exportJobCreateSchema = z.object({
  reportType: z.enum(REPORT_TYPES),
  format: z.enum(["csv", "json"]).default("csv"),
  facilityId: uuid.optional(),
  from: dateOnly,
  to: dateOnly,
  practitionerId: uuid.optional(),
});
export type ExportJobCreateInput = z.infer<typeof exportJobCreateSchema>;

export const auditSearchQuerySchema = z.object({
  actorUserId: uuid.optional(),
  action: z.string().trim().max(200).optional(),
  entityType: z.string().trim().max(100).optional(),
  entityId: uuid.optional(),
  facilityId: uuid.optional(),
  from: z.string().datetime().optional(),
  to: z.string().datetime().optional(),
  page,
  pageSize,
});
export type AuditSearchQuery = z.infer<typeof auditSearchQuerySchema>;

export const dataExportRequestSchema = z.object({
  scope: z.enum(["patient", "organization"]),
  patientId: uuid.optional(),
  reason: optionalText(500),
});
export type DataExportRequestInput = z.infer<typeof dataExportRequestSchema>;

export const dataExportDecisionSchema = z.object({
  note: optionalText(500),
});
export type DataExportDecisionInput = z.infer<typeof dataExportDecisionSchema>;

import { randomUUID } from "node:crypto";
import type {
  AuditSearchQuery,
  DashboardQuery,
  DataExportDecisionInput,
  DataExportRequestInput,
  ExportJobCreateInput,
  ReportQuery,
  ReportType,
} from "@clinicflow/shared";
import { principalHasPermission, type Principal, type RequestMeta } from "../auth/auth.service";
import { invoiceBalanceMinor, requireBillingPermission } from "./billing.service";
import { ClinicError } from "./clinic.service";
import type {
  AuditLogRecord,
  ClinicStore,
  DataExportRequestRecord,
  ReportExportJobRecord,
} from "./store";
import { addDays, utcToZonedParts, zonedTimeToUtc } from "./timezone";

/**
 * Phase 7: dashboard aggregates, reports, async export jobs, audit
 * search and data export requests.
 *
 * - reports.read gates dashboard/reports. In the frozen role map a
 *   doctor has no reports.read, so doctors cannot open reports at
 *   all (there is no silent "own workload" widening).
 * - exports.manage gates export jobs and data export requests; the
 *   audit export additionally needs audit.read, and a data export
 *   must be approved by a different user than the requester.
 * - Dates are facility-local (organization timezone when no
 *   facility filter is given) and converted to UTC ranges.
 * - Aggregations run over bounded store queries; export content is
 *   capped at 1 MB.
 */

const EXPORT_MAX_BYTES = 1_000_000;
const SECRET_KEY = /password|token|secret|hash|otp|pin/i;

export function stripSecrets(value: unknown): unknown {
  if (Array.isArray(value)) return value.map(stripSecrets);
  if (value !== null && typeof value === "object") {
    const out: Record<string, unknown> = {};
    for (const [key, entry] of Object.entries(value as Record<string, unknown>)) {
      if (!SECRET_KEY.test(key)) out[key] = stripSecrets(entry);
    }
    return out;
  }
  return value;
}

export function toCsv(rows: Array<Record<string, unknown>>): string {
  if (rows.length === 0) return "";
  const headers = Object.keys(rows[0]);
  const escape = (value: unknown): string => {
    const text = value === null || value === undefined ? "" : String(value);
    return /[",\n]/.test(text) ? `"${text.replaceAll('"', '""')}"` : text;
  };
  return [
    headers.join(","),
    ...rows.map((row) => headers.map((header) => escape(row[header])).join(",")),
  ].join("\n");
}

interface Range {
  timezone: string;
  fromUtc: Date;
  toUtc: Date;
}

export class ReportsService {
  constructor(private readonly store: ClinicStore) {}

  private async range(
    tx: ClinicStore,
    principal: Principal,
    facilityId: string | undefined,
    from: string,
    to: string,
  ): Promise<Range> {
    if (from > to) throw new ClinicError(400, "from must be on or before to");
    let timezone = "Asia/Dhaka";
    if (facilityId) {
      const facility = await tx.findFacility(principal.organizationId, facilityId);
      if (!facility) throw new ClinicError(404, "facility not found");
      timezone = facility.timezone;
    } else {
      const org = await tx.findOrganization(principal.organizationId);
      timezone = org?.timezone ?? timezone;
    }
    return {
      timezone,
      fromUtc: zonedTimeToUtc(from, "00:00", timezone),
      toUtc: zonedTimeToUtc(addDays(to, 1), "00:00", timezone),
    };
  }

  private localDate(at: Date, timezone: string): string {
    return utcToZonedParts(at, timezone).date;
  }

  /* Dashboard ------------------------------------------------------ */

  async dashboard(principal: Principal, input: DashboardQuery): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["reports.read"], input.facilityId);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const facility = await tx.findFacility(principal.organizationId, input.facilityId);
      if (!facility) throw new ClinicError(404, "facility not found");
      const date = input.date ?? utcToZonedParts(new Date(), facility.timezone).date;
      const range = await this.range(tx, principal, input.facilityId, date, date);
      const [appointments, queueEntries, encounters, payments, refunds, invoices] =
        await Promise.all([
          tx.listAppointments({
            organizationId: principal.organizationId,
            facilityId: input.facilityId,
            fromUtc: range.fromUtc,
            toUtc: range.toUtc,
          }),
          tx.listQueueEntriesInRange({
            organizationId: principal.organizationId,
            facilityId: input.facilityId,
            fromDate: date,
            toDate: date,
          }),
          tx.listEncounters({
            organizationId: principal.organizationId,
            facilityId: input.facilityId,
            status: "completed",
            limit: 5000,
          }),
          tx.listPaymentsInRange({
            organizationId: principal.organizationId,
            facilityId: input.facilityId,
            fromUtc: range.fromUtc,
            toUtc: range.toUtc,
          }),
          tx.listRefundsInRange({
            organizationId: principal.organizationId,
            facilityId: input.facilityId,
            fromUtc: range.fromUtc,
            toUtc: range.toUtc,
          }),
          tx.listInvoices({
            organizationId: principal.organizationId,
            facilityId: input.facilityId,
            page: 1,
            pageSize: 100,
          }),
        ]);
      const byStatus = (statuses: string[], values: string[]): Record<string, number> =>
        Object.fromEntries(
          statuses.map((status) => [status, values.filter((v) => v === status).length]),
        );
      const waits = queueEntries
        .filter((entry) => entry.servingAt || entry.calledAt)
        .map(
          (entry) =>
            ((entry.servingAt ?? entry.calledAt)!.getTime() - entry.checkedInAt.getTime()) / 60_000,
        )
        .filter((minutes) => minutes >= 0);
      const gross = payments.reduce((sum, p) => sum + p.amountMinor, 0);
      const refunded = refunds
        .filter((r) => r.status === "approved")
        .reduce((sum, r) => sum + r.amountMinor, 0);
      // Outstanding across open invoices (first 100 by recency; the
      // invoice list endpoint is the exact source for large clinics).
      const open = await tx.listInvoicesInRange({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        fromUtc: new Date(0),
        toUtc: new Date(Date.now() + 86_400_000),
      });
      const outstanding = open
        .filter((invoice) => ["issued", "partially_paid"].includes(invoice.status))
        .reduce((sum, invoice) => sum + Math.max(invoiceBalanceMinor(invoice), 0), 0);
      void invoices;
      return {
        facilityId: input.facilityId,
        date,
        timezone: facility.timezone,
        appointments: {
          total: appointments.length,
          byStatus: byStatus(
            [
              "requested",
              "confirmed",
              "checked_in",
              "in_progress",
              "completed",
              "cancelled",
              "no_show",
            ],
            appointments.map((a) => a.status),
          ),
          noShows: appointments.filter((a) => a.status === "no_show").length,
        },
        queue: {
          total: queueEntries.length,
          byStatus: byStatus(
            ["waiting", "called", "serving", "skipped", "completed", "cancelled"],
            queueEntries.map((e) => e.status),
          ),
          averageWaitMinutes:
            waits.length === 0
              ? null
              : Math.round((waits.reduce((a, b) => a + b, 0) / waits.length) * 10) / 10,
        },
        consultationsCompleted: encounters.filter(
          (e) => e.completedAt && e.completedAt >= range.fromUtc && e.completedAt < range.toUtc,
        ).length,
        revenue: {
          currency: payments[0]?.currency ?? refunds[0]?.currency ?? null,
          grossCollectedMinor: gross,
          refundsApprovedMinor: refunded,
          netCollectedMinor: gross - refunded,
          paymentCount: payments.length,
        },
        outstandingBalanceMinor: outstanding,
      };
    });
  }

  /* Reports -------------------------------------------------------- */

  private async revenueRows(
    tx: ClinicStore,
    principal: Principal,
    input: ReportQuery,
    range: Range,
  ): Promise<{ rows: Array<Record<string, unknown>>; summary: Record<string, unknown> }> {
    const [payments, refunds, invoices] = await Promise.all([
      tx.listPaymentsInRange({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        fromUtc: range.fromUtc,
        toUtc: range.toUtc,
      }),
      tx.listRefundsInRange({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        fromUtc: range.fromUtc,
        toUtc: range.toUtc,
      }),
      tx.listInvoicesInRange({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        fromUtc: range.fromUtc,
        toUtc: range.toUtc,
      }),
    ]);
    const byDayMethod = new Map<string, Record<string, unknown>>();
    for (const payment of payments) {
      const date = this.localDate(payment.receivedAt, range.timezone);
      const key = `${date}|${payment.method}|${payment.currency}`;
      const row = byDayMethod.get(key) ?? {
        date,
        method: payment.method,
        currency: payment.currency,
        grossMinor: 0,
        refundsMinor: 0,
        netMinor: 0,
        paymentCount: 0,
      };
      row.grossMinor = Number(row.grossMinor) + payment.amountMinor;
      row.paymentCount = Number(row.paymentCount) + 1;
      byDayMethod.set(key, row);
    }
    for (const refund of refunds.filter((r) => r.status === "approved")) {
      const date = this.localDate(refund.refundedAt ?? refund.createdAt, range.timezone);
      const key = `${date}|${refund.method}|${refund.currency}`;
      const row = byDayMethod.get(key) ?? {
        date,
        method: refund.method,
        currency: refund.currency,
        grossMinor: 0,
        refundsMinor: 0,
        netMinor: 0,
        paymentCount: 0,
      };
      row.refundsMinor = Number(row.refundsMinor) + refund.amountMinor;
      byDayMethod.set(key, row);
    }
    const rows: Array<Record<string, unknown>> = [...byDayMethod.values()]
      .map((row): Record<string, unknown> => ({
        ...row,
        netMinor: Number(row.grossMinor) - Number(row.refundsMinor),
      }))
      .sort((a, b) => String(a.date).localeCompare(String(b.date)));

    const byCategory = new Map<string, number>();
    let invoicedTotal = 0;
    let outstanding = 0;
    for (const invoice of invoices) {
      if (invoice.status === "draft" || invoice.status === "void") continue;
      invoicedTotal += invoice.totalMinor + invoice.adjustmentMinor;
      outstanding += Math.max(invoiceBalanceMinor(invoice), 0);
      const items = await tx.listInvoiceItems(principal.organizationId, invoice.id);
      for (const item of items) {
        const net = item.lineTotalMinor - item.discountMinor + item.taxMinor;
        byCategory.set(item.category, (byCategory.get(item.category) ?? 0) + net);
      }
    }
    const gross = payments.reduce((sum, p) => sum + p.amountMinor, 0);
    const refunded = refunds
      .filter((r) => r.status === "approved")
      .reduce((sum, r) => sum + r.amountMinor, 0);
    return {
      rows,
      summary: {
        grossCollectedMinor: gross,
        refundsApprovedMinor: refunded,
        netCollectedMinor: gross - refunded,
        invoicedTotalMinor: invoicedTotal,
        outstandingMinor: outstanding,
        byCategory: [...byCategory.entries()].map(([category, amountMinor]) => ({
          category,
          amountMinor,
        })),
      },
    };
  }

  private async reportRows(
    tx: ClinicStore,
    principal: Principal,
    reportType: ReportType,
    input: ReportQuery,
  ): Promise<{ rows: Array<Record<string, unknown>>; summary: Record<string, unknown> }> {
    const range = await this.range(tx, principal, input.facilityId, input.from, input.to);
    if (reportType === "revenue") return this.revenueRows(tx, principal, input, range);

    if (reportType === "no_show") {
      const appointments = await tx.listAppointments({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        practitionerId: input.practitionerId,
        status: "no_show",
        fromUtc: range.fromUtc,
        toUtc: range.toUtc,
      });
      const grouped = new Map<string, Record<string, unknown>>();
      for (const appointment of appointments) {
        const date = this.localDate(appointment.startsAt, range.timezone);
        const key = `${date}|${appointment.practitionerId}`;
        const row = grouped.get(key) ?? {
          date,
          practitionerId: appointment.practitionerId,
          practitionerName: null,
          noShowCount: 0,
        };
        row.noShowCount = Number(row.noShowCount) + 1;
        grouped.set(key, row);
      }
      for (const row of grouped.values()) {
        const practitioner = await tx.findPractitioner(
          principal.organizationId,
          String(row.practitionerId),
        );
        row.practitionerName = practitioner?.fullName ?? null;
      }
      const rows = [...grouped.values()].sort((a, b) =>
        String(a.date).localeCompare(String(b.date)),
      );
      return { rows, summary: { totalNoShows: appointments.length } };
    }

    if (reportType === "workload") {
      const [encounters, appointments] = await Promise.all([
        tx.listEncounters({
          organizationId: principal.organizationId,
          facilityId: input.facilityId,
          practitionerId: input.practitionerId,
          status: "completed",
          limit: 5000,
        }),
        tx.listAppointments({
          organizationId: principal.organizationId,
          facilityId: input.facilityId,
          practitionerId: input.practitionerId,
          status: "completed",
          fromUtc: range.fromUtc,
          toUtc: range.toUtc,
        }),
      ]);
      const grouped = new Map<string, Record<string, unknown>>();
      const rowFor = (practitionerId: string): Record<string, unknown> => {
        const row = grouped.get(practitionerId) ?? {
          practitionerId,
          practitionerName: null,
          consultationsCompleted: 0,
          appointmentsCompleted: 0,
        };
        grouped.set(practitionerId, row);
        return row;
      };
      for (const encounter of encounters) {
        if (
          encounter.completedAt &&
          encounter.completedAt >= range.fromUtc &&
          encounter.completedAt < range.toUtc
        ) {
          const row = rowFor(encounter.practitionerId);
          row.consultationsCompleted = Number(row.consultationsCompleted) + 1;
        }
      }
      for (const appointment of appointments) {
        const row = rowFor(appointment.practitionerId);
        row.appointmentsCompleted = Number(row.appointmentsCompleted) + 1;
      }
      for (const row of grouped.values()) {
        const practitioner = await tx.findPractitioner(
          principal.organizationId,
          String(row.practitionerId),
        );
        row.practitionerName = practitioner?.fullName ?? null;
      }
      return {
        rows: [...grouped.values()],
        summary: {
          totalConsultations: [...grouped.values()].reduce(
            (sum, row) => sum + Number(row.consultationsCompleted),
            0,
          ),
        },
      };
    }

    if (reportType === "queue_wait") {
      const entries = await tx.listQueueEntriesInRange({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        fromDate: input.from,
        toDate: input.to,
      });
      const grouped = new Map<string, typeof entries>();
      for (const entry of entries) {
        grouped.set(entry.serviceDate, [...(grouped.get(entry.serviceDate) ?? []), entry]);
      }
      const rows = [...grouped.entries()]
        .sort(([a], [b]) => a.localeCompare(b))
        .map(([date, dayEntries]) => {
          const waits = dayEntries
            .filter((e) => e.servingAt || e.calledAt)
            .map((e) => ((e.servingAt ?? e.calledAt)!.getTime() - e.checkedInAt.getTime()) / 60_000)
            .filter((m) => m >= 0);
          const services = dayEntries
            .filter((e) => e.servingAt && e.completedAt)
            .map((e) => (e.completedAt!.getTime() - e.servingAt!.getTime()) / 60_000)
            .filter((m) => m >= 0);
          const average = (values: number[]): number | null =>
            values.length === 0
              ? null
              : Math.round((values.reduce((a, b) => a + b, 0) / values.length) * 10) / 10;
          return {
            date,
            totalEntries: dayEntries.length,
            completed: dayEntries.filter((e) => e.status === "completed").length,
            noShowOrCancelled: dayEntries.filter((e) => e.status === "cancelled").length,
            averageWaitMinutes: average(waits),
            maxWaitMinutes: waits.length === 0 ? null : Math.round(Math.max(...waits) * 10) / 10,
            averageServiceMinutes: average(services),
          };
        });
      return { rows, summary: { totalEntries: entries.length } };
    }

    // audit export rows
    const rows: Array<Record<string, unknown>> = [];
    for (let page = 1; page <= 50; page += 1) {
      const result = await tx.searchAuditLogs({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        fromUtc: range.fromUtc,
        toUtc: range.toUtc,
        page,
        pageSize: 100,
      });
      for (const entry of result.items) rows.push(this.publicAudit(entry));
      if (rows.length >= result.total) break;
    }
    return { rows, summary: { totalEvents: rows.length } };
  }

  async report(
    principal: Principal,
    reportType: Exclude<ReportType, "audit">,
    input: ReportQuery,
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["reports.read"], input.facilityId ?? null);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const { rows, summary } = await this.reportRows(tx, principal, reportType, input);
      return {
        reportType,
        from: input.from,
        to: input.to,
        facilityId: input.facilityId ?? null,
        rows,
        summary,
      };
    });
  }

  /* Export jobs ---------------------------------------------------- */

  private publicJob(job: ReportExportJobRecord): Record<string, unknown> {
    const { resultContent, ...rest } = job;
    return { ...rest, hasResult: resultContent !== null };
  }

  async createExportJob(
    principal: Principal,
    input: ExportJobCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["exports.manage"], input.facilityId ?? null);
    if (input.reportType === "audit") {
      requireBillingPermission(principal, ["audit.read"], input.facilityId ?? null);
    }
    return this.store.withTenant(principal.organizationId, async (tx) => {
      await this.range(tx, principal, input.facilityId, input.from, input.to);
      const job: ReportExportJobRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: input.facilityId ?? null,
        requestedByUserId: principal.userId,
        reportType: input.reportType,
        format: input.format,
        params: {
          from: input.from,
          to: input.to,
          facilityId: input.facilityId ?? null,
          practitionerId: input.practitionerId ?? null,
        },
        status: "pending",
        resultContent: null,
        resultSizeBytes: null,
        rowCount: null,
        error: null,
        createdAt: new Date(),
        startedAt: null,
        completedAt: null,
      };
      await tx.createReportExportJob(job);
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: job.facilityId,
        actorUserId: principal.userId,
        action: "reports.export.requested",
        entityType: "report_export_job",
        entityId: job.id,
        after: {
          reportType: input.reportType,
          format: input.format,
          from: input.from,
          to: input.to,
        },
        ipAddress: meta.ipAddress ?? null,
        userAgent: meta.userAgent ?? null,
      });
      return this.publicJob(job);
    });
  }

  async listExportJobs(principal: Principal): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["exports.manage"]);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const jobs = await tx.listReportExportJobs(principal.organizationId);
      return { items: jobs.map((job) => this.publicJob(job)), total: jobs.length };
    });
  }

  async processExportJob(
    principal: Principal,
    jobId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["exports.manage"]);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const job = await tx.findReportExportJob(principal.organizationId, jobId);
      if (!job) throw new ClinicError(404, "export job not found");
      if (job.reportType === "audit") {
        requireBillingPermission(principal, ["audit.read"], job.facilityId);
      }
      if (job.status === "completed") return this.publicJob(job);
      if (job.status === "processing") {
        throw new ClinicError(409, "export job is already processing", {
          code: "export_processing",
        });
      }
      await tx.updateReportExportJob(principal.organizationId, jobId, {
        status: "processing",
        startedAt: new Date(),
        error: null,
      });
      try {
        const input: ReportQuery = {
          facilityId: (job.params.facilityId as string | null) ?? undefined,
          from: String(job.params.from),
          to: String(job.params.to),
          practitionerId: (job.params.practitionerId as string | null) ?? undefined,
        };
        const { rows, summary } = await this.reportRows(
          tx,
          principal,
          job.reportType as ReportType,
          input,
        );
        const content =
          job.format === "json"
            ? JSON.stringify({ reportType: job.reportType, ...input, rows, summary }, null, 2)
            : toCsv(rows);
        const size = Buffer.byteLength(content, "utf8");
        if (size > EXPORT_MAX_BYTES) {
          throw new Error(`export exceeds ${EXPORT_MAX_BYTES} bytes; narrow the date range`);
        }
        const updated = await tx.updateReportExportJob(principal.organizationId, jobId, {
          status: "completed",
          resultContent: content,
          resultSizeBytes: size,
          rowCount: rows.length,
          completedAt: new Date(),
        });
        await tx.audit({
          organizationId: principal.organizationId,
          facilityId: job.facilityId,
          actorUserId: principal.userId,
          action: "reports.export.completed",
          entityType: "report_export_job",
          entityId: jobId,
          after: { reportType: job.reportType, rowCount: rows.length, sizeBytes: size },
          ipAddress: meta.ipAddress ?? null,
          userAgent: meta.userAgent ?? null,
        });
        return this.publicJob(updated ?? job);
      } catch (error) {
        const message = error instanceof Error ? error.message : "export failed";
        const updated = await tx.updateReportExportJob(principal.organizationId, jobId, {
          status: "failed",
          error: message,
          completedAt: new Date(),
        });
        return this.publicJob(updated ?? job);
      }
    });
  }

  async downloadExportJob(
    principal: Principal,
    jobId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["exports.manage"]);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const job = await tx.findReportExportJob(principal.organizationId, jobId);
      if (!job) throw new ClinicError(404, "export job not found");
      if (job.reportType === "audit") {
        requireBillingPermission(principal, ["audit.read"], job.facilityId);
      }
      if (job.status !== "completed" || job.resultContent === null) {
        throw new ClinicError(409, "export job is not completed", {
          code: "export_not_ready",
          status: job.status,
        });
      }
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: job.facilityId,
        actorUserId: principal.userId,
        action: "reports.export.downloaded",
        entityType: "report_export_job",
        entityId: jobId,
        after: { reportType: job.reportType, sizeBytes: job.resultSizeBytes },
        ipAddress: meta.ipAddress ?? null,
        userAgent: meta.userAgent ?? null,
      });
      return {
        id: job.id,
        filename: `clinicflow-${job.reportType}-${String(job.params.from)}-${String(job.params.to)}.${job.format}`,
        contentType: job.format === "json" ? "application/json" : "text/csv",
        sizeBytes: job.resultSizeBytes,
        rowCount: job.rowCount,
        content: job.resultContent,
      };
    });
  }

  /* Audit search --------------------------------------------------- */

  private publicAudit(entry: AuditLogRecord): Record<string, unknown> {
    return {
      id: entry.id,
      facilityId: entry.facilityId,
      actorUserId: entry.actorUserId,
      action: entry.action,
      entityType: entry.entityType,
      entityId: entry.entityId,
      after: entry.after ? stripSecrets(entry.after) : null,
      createdAt: entry.createdAt,
    };
  }

  async searchAudit(
    principal: Principal,
    input: AuditSearchQuery,
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["audit.read"], input.facilityId ?? null);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const result = await tx.searchAuditLogs({
        organizationId: principal.organizationId,
        actorUserId: input.actorUserId,
        action: input.action,
        entityType: input.entityType,
        entityId: input.entityId,
        facilityId: input.facilityId,
        fromUtc: input.from ? new Date(input.from) : undefined,
        toUtc: input.to ? new Date(input.to) : undefined,
        page: input.page,
        pageSize: input.pageSize,
      });
      return {
        items: result.items.map((entry) => this.publicAudit(entry)),
        total: result.total,
        page: input.page,
        pageSize: input.pageSize,
      };
    });
  }

  /* Data export requests ------------------------------------------- */

  private publicDataExport(
    request: DataExportRequestRecord,
    includeBundle: boolean,
  ): Record<string, unknown> {
    const { bundle, ...rest } = request;
    return { ...rest, hasBundle: bundle !== null, ...(includeBundle ? { bundle } : {}) };
  }

  async createDataExportRequest(
    principal: Principal,
    input: DataExportRequestInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["exports.manage"]);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      if (input.scope === "patient") {
        if (!input.patientId) {
          throw new ClinicError(400, "patientId is required for a patient data export");
        }
        const patient = await tx.findPatient(principal.organizationId, input.patientId);
        if (!patient) throw new ClinicError(404, "patient not found");
      }
      const now = new Date();
      const request: DataExportRequestRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        patientId: input.scope === "patient" ? (input.patientId ?? null) : null,
        scope: input.scope,
        status: "requested",
        reason: input.reason ?? null,
        requestedByUserId: principal.userId,
        decidedByUserId: null,
        decidedAt: null,
        decisionNote: null,
        bundle: null,
        createdAt: now,
        updatedAt: now,
      };
      await tx.createDataExportRequest(request);
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "data_export.requested",
        entityType: "data_export_request",
        entityId: request.id,
        after: { scope: input.scope, patientId: request.patientId },
        ipAddress: meta.ipAddress ?? null,
        userAgent: meta.userAgent ?? null,
      });
      return this.publicDataExport(request, false);
    });
  }

  async listDataExportRequests(principal: Principal): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["exports.manage"]);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const requests = await tx.listDataExportRequests(principal.organizationId);
      return {
        items: requests.map((request) => this.publicDataExport(request, false)),
        total: requests.length,
      };
    });
  }

  private async buildPatientBundle(
    tx: ClinicStore,
    principal: Principal,
    patientId: string,
    includeClinical: boolean,
  ): Promise<Record<string, unknown>> {
    const patient = await tx.findPatient(principal.organizationId, patientId);
    if (!patient) throw new ClinicError(404, "patient not found");
    const [contacts, identifiers, appointments, encounters, prescriptions, invoices] =
      await Promise.all([
        tx.listContacts(principal.organizationId, patientId),
        tx.listIdentifiers(principal.organizationId, patientId),
        tx.listAppointments({ organizationId: principal.organizationId, patientId }),
        tx.listEncounters({ organizationId: principal.organizationId, patientId, limit: 500 }),
        tx.listPrescriptions({ organizationId: principal.organizationId, patientId }),
        tx.listInvoices({
          organizationId: principal.organizationId,
          patientId,
          page: 1,
          pageSize: 100,
        }),
      ]);
    const encounterSummaries = [];
    for (const encounter of encounters) {
      const note = includeClinical
        ? await tx.findCurrentNote(principal.organizationId, encounter.id)
        : null;
      encounterSummaries.push({
        id: encounter.id,
        facilityId: encounter.facilityId,
        practitionerId: encounter.practitionerId,
        status: encounter.status,
        startedAt: encounter.startedAt,
        completedAt: encounter.completedAt,
        ...(includeClinical
          ? { note: note?.content ?? null, noteStatus: note?.status ?? null }
          : {}),
      });
    }
    const prescriptionSummaries = [];
    for (const prescription of prescriptions) {
      prescriptionSummaries.push({
        id: prescription.id,
        prescriptionNumber: prescription.prescriptionNumber,
        status: prescription.status,
        signedAt: prescription.signedAt,
        ...(includeClinical
          ? {
              items: await tx.listPrescriptionItems(principal.organizationId, prescription.id),
              advice: prescription.advice,
            }
          : {}),
      });
    }
    return {
      scope: "patient",
      generatedAt: new Date().toISOString(),
      clinicalContentIncluded: includeClinical,
      patient: {
        id: patient.id,
        patientNumber: patient.patientNumber,
        fullName: patient.fullName,
        dateOfBirth: patient.dateOfBirth,
        sex: patient.sex,
        ...(includeClinical ? { bloodGroup: patient.bloodGroup } : {}),
        phone: patient.phone,
        email: patient.email,
        addressLine: patient.addressLine,
        city: patient.city,
        emergencyContactName: patient.emergencyContactName,
        emergencyContactPhone: patient.emergencyContactPhone,
      },
      contacts,
      identifiers,
      appointments: appointments.map((a) => ({
        id: a.id,
        facilityId: a.facilityId,
        practitionerId: a.practitionerId,
        status: a.status,
        startsAt: a.startsAt,
        endsAt: a.endsAt,
        source: a.source,
      })),
      encounters: encounterSummaries,
      prescriptions: prescriptionSummaries,
      invoices: invoices.items.map((invoice) => ({
        id: invoice.id,
        invoiceNumber: invoice.invoiceNumber,
        status: invoice.status,
        currency: invoice.currency,
        totalMinor: invoice.totalMinor,
        paidMinor: invoice.paidMinor,
        balanceDueMinor: Math.max(invoiceBalanceMinor(invoice), 0),
        issuedAt: invoice.issuedAt,
      })),
    };
  }

  async decideDataExportRequest(
    principal: Principal,
    requestId: string,
    approve: boolean,
    input: DataExportDecisionInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["exports.manage"]);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const request = await tx.findDataExportRequest(principal.organizationId, requestId);
      if (!request) throw new ClinicError(404, "data export request not found");
      if (request.status !== "requested") {
        throw new ClinicError(409, "data export request has already been decided", {
          code: "data_export_decided",
        });
      }
      if (request.requestedByUserId === principal.userId) {
        throw new ClinicError(403, "the requester cannot approve their own data export", {
          code: "data_export_self_approval",
        });
      }
      const now = new Date();
      if (!approve) {
        const updated = await tx.updateDataExportRequest(principal.organizationId, requestId, {
          status: "rejected",
          decidedByUserId: principal.userId,
          decidedAt: now,
          decisionNote: input.note ?? null,
        });
        await tx.audit({
          organizationId: principal.organizationId,
          actorUserId: principal.userId,
          action: "data_export.rejected",
          entityType: "data_export_request",
          entityId: requestId,
          ipAddress: meta.ipAddress ?? null,
          userAgent: meta.userAgent ?? null,
        });
        return this.publicDataExport(updated ?? request, false);
      }
      const includeClinical = principalHasPermission(principal, "encounters.read", null);
      let bundle: Record<string, unknown>;
      if (request.scope === "patient" && request.patientId) {
        bundle = await this.buildPatientBundle(tx, principal, request.patientId, includeClinical);
      } else {
        const org = await tx.findOrganization(principal.organizationId);
        const patients = await tx.searchPatients(principal.organizationId, "", 1, 100);
        const invoices = await tx.listInvoicesInRange({
          organizationId: principal.organizationId,
          fromUtc: new Date(0),
          toUtc: new Date(Date.now() + 86_400_000),
        });
        bundle = {
          scope: "organization",
          generatedAt: now.toISOString(),
          clinicalContentIncluded: false,
          organization: org,
          patientCountSample: patients.total,
          patients: patients.items.map((patient) => ({
            id: patient.id,
            patientNumber: patient.patientNumber,
            fullName: patient.fullName,
            phone: patient.phone,
          })),
          invoiceCount: invoices.length,
          outstandingMinor: invoices
            .filter((invoice) => ["issued", "partially_paid"].includes(invoice.status))
            .reduce((sum, invoice) => sum + Math.max(invoiceBalanceMinor(invoice), 0), 0),
          note: "Organization bundle is a bounded summary, not a full database dump.",
        };
      }
      const updated = await tx.updateDataExportRequest(principal.organizationId, requestId, {
        status: "ready",
        decidedByUserId: principal.userId,
        decidedAt: now,
        decisionNote: input.note ?? null,
        bundle,
      });
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "data_export.approved",
        entityType: "data_export_request",
        entityId: requestId,
        after: {
          scope: request.scope,
          patientId: request.patientId,
          clinicalContentIncluded: includeClinical && request.scope === "patient",
        },
        ipAddress: meta.ipAddress ?? null,
        userAgent: meta.userAgent ?? null,
      });
      return this.publicDataExport(updated ?? request, false);
    });
  }

  async downloadDataExport(
    principal: Principal,
    requestId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["exports.manage"]);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const request = await tx.findDataExportRequest(principal.organizationId, requestId);
      if (!request) throw new ClinicError(404, "data export request not found");
      if (request.status !== "ready" || !request.bundle) {
        throw new ClinicError(409, "data export is not ready", {
          code: "data_export_not_ready",
          status: request.status,
        });
      }
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "data_export.downloaded",
        entityType: "data_export_request",
        entityId: requestId,
        after: { scope: request.scope, patientId: request.patientId },
        ipAddress: meta.ipAddress ?? null,
        userAgent: meta.userAgent ?? null,
      });
      return this.publicDataExport(request, true);
    });
  }
}

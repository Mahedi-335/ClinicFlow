import { randomUUID } from "node:crypto";
import type {
  NotificationCreateInput,
  NotificationListQuery,
  NotificationPreferenceInput,
  NotificationProcessInput,
} from "@clinicflow/shared";
import { principalHasPermission, type Principal, type RequestMeta } from "../auth/auth.service";
import { requireBillingPermission } from "./billing.service";
import { ClinicError } from "./clinic.service";
import type { ClinicStore, NotificationAttemptRecord, NotificationFullRecord } from "./store";

/**
 * Phase 7: notification delivery.
 *
 * - Adapters per channel (email/SMS/push/in_app). Default is a
 *   console/memory adapter: nothing leaves the machine. Setting
 *   NOTIFICATION_WEBHOOK_URL switches sms/email/push to an HTTP
 *   webhook adapter (POST JSON, optional bearer token from
 *   NOTIFICATION_WEBHOOK_TOKEN) so a real provider gateway can be
 *   plugged in without code changes. No provider credentials are
 *   stored in the repo and tests never send for real.
 * - Templates never put clinical detail in SMS/email bodies.
 * - Consent/opt-out is per patient + channel. An opted-out channel
 *   is suppressed at send time, except critical clinical in-app
 *   notifications to staff, which are never suppressed.
 * - Failures are logged per attempt and retried with backoff
 *   (1m, 5m, 15m, 60m) up to maxAttempts.
 */

export interface NotificationMessage {
  notificationId: string;
  organizationId: string;
  channel: string;
  templateCode: string;
  title: string;
  body: string;
  recipientAddress: string | null;
  recipientUserId: string | null;
  patientId: string | null;
  payload: Record<string, unknown>;
}

export interface NotificationAdapter {
  readonly channel: string;
  readonly provider: string;
  send(message: NotificationMessage): Promise<{ status: "sent" | "delivered" }>;
}

/** Dev/test adapter: records messages, sends nothing externally. */
export class MemoryNotificationAdapter implements NotificationAdapter {
  readonly sent: NotificationMessage[] = [];
  failuresRemaining = 0;
  alwaysFail = false;

  constructor(
    readonly channel: string,
    readonly provider: string = "memory",
  ) {}

  async send(message: NotificationMessage): Promise<{ status: "sent" | "delivered" }> {
    if (this.alwaysFail || this.failuresRemaining > 0) {
      if (this.failuresRemaining > 0) this.failuresRemaining -= 1;
      throw new Error(`${this.channel} provider unavailable (simulated)`);
    }
    this.sent.push(message);
    return { status: this.channel === "in_app" ? "delivered" : "sent" };
  }
}

/** HTTP webhook adapter stub for a provider gateway. */
export class WebhookNotificationAdapter implements NotificationAdapter {
  readonly provider = "webhook";

  constructor(
    readonly channel: string,
    private readonly url: string,
    private readonly token: string | null,
  ) {}

  async send(message: NotificationMessage): Promise<{ status: "sent" | "delivered" }> {
    const response = await fetch(this.url, {
      method: "POST",
      headers: {
        "content-type": "application/json",
        ...(this.token ? { authorization: `Bearer ${this.token}` } : {}),
      },
      body: JSON.stringify(message),
      signal: AbortSignal.timeout(10_000),
    });
    if (!response.ok) {
      throw new Error(`notification webhook responded ${response.status}`);
    }
    return { status: "sent" };
  }
}

export function notificationAdaptersFromEnv(
  env: NodeJS.ProcessEnv = process.env,
): Record<string, NotificationAdapter> {
  const webhookUrl = env.NOTIFICATION_WEBHOOK_URL;
  const adapters: Record<string, NotificationAdapter> = {};
  for (const channel of ["in_app", "sms", "email", "push"]) {
    adapters[channel] =
      webhookUrl && channel !== "in_app"
        ? new WebhookNotificationAdapter(
            channel,
            webhookUrl,
            env.NOTIFICATION_WEBHOOK_TOKEN ?? null,
          )
        : new MemoryNotificationAdapter(
            channel,
            env.NODE_ENV === "production" ? "console" : "memory",
          );
  }
  return adapters;
}

/** Generic templates: no clinical detail in SMS/email bodies. */
export function renderNotificationTemplate(
  templateCode: string,
  variables: Record<string, string>,
): { title: string; body: string } {
  const clinic = variables.clinicName ?? "your clinic";
  switch (templateCode) {
    case "appointment_reminder":
      return {
        title: "Appointment reminder",
        body: `Reminder: your appointment at ${clinic} is on ${variables.date ?? ""} at ${variables.time ?? ""}. Please arrive a little early.`,
      };
    case "queue_called":
      return {
        title: "Your turn is coming",
        body: `Token ${variables.tokenNumber ?? ""} at ${clinic}: please go to ${variables.roomName ?? "the consultation room"}.`,
      };
    case "result_ready":
      return {
        title: "Report ready",
        body: `Your report at ${clinic} is ready. Please contact the clinic to collect or discuss it.`,
      };
    case "payment_receipt":
      return {
        title: "Payment received",
        body: `Your payment${variables.invoiceNumber ? ` for invoice ${variables.invoiceNumber}` : ""} at ${clinic} has been received. Thank you.`,
      };
    case "diagnostic_result_critical":
      return {
        title: "Critical diagnostic result",
        body: "A critical diagnostic result needs review. Open ClinicFlow to review it.",
      };
    default:
      return { title: "ClinicFlow notification", body: `You have an update from ${clinic}.` };
  }
}

export function retryBackoffMinutes(attemptNumber: number): number {
  const schedule = [1, 5, 15, 60];
  return schedule[Math.min(attemptNumber - 1, schedule.length - 1)] ?? 60;
}

export class NotificationsService {
  constructor(
    private readonly store: ClinicStore,
    private readonly adapters: Record<string, NotificationAdapter> = notificationAdaptersFromEnv(),
  ) {}

  private publicNotification(notification: NotificationFullRecord): Record<string, unknown> {
    return { ...notification };
  }

  private requireProcessPermission(principal: Principal): void {
    if (
      !principalHasPermission(principal, "exports.manage", null) &&
      !principalHasPermission(principal, "organization.manage", null)
    ) {
      throw new ClinicError(403, "missing permission: exports.manage");
    }
  }

  async createNotification(
    principal: Principal,
    input: NotificationCreateInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(
      principal,
      ["appointments.manage", "queue.manage", "billing.create", "reports.read"],
      input.facilityId ?? null,
    );
    return this.store.withTenant(principal.organizationId, async (tx) => {
      let recipientAddress: string | null = null;
      if (input.patientId) {
        const patient = await tx.findPatient(principal.organizationId, input.patientId);
        if (!patient) throw new ClinicError(404, "patient not found");
        recipientAddress =
          input.channel === "sms"
            ? patient.phone
            : input.channel === "email"
              ? patient.email
              : null;
      }
      if (
        input.facilityId &&
        !(await tx.findFacility(principal.organizationId, input.facilityId))
      ) {
        throw new ClinicError(404, "facility not found");
      }
      const { title, body } = renderNotificationTemplate(input.templateCode, input.variables);
      const now = new Date();
      const scheduledAt = input.scheduledAt ? new Date(input.scheduledAt) : null;
      const notification: NotificationFullRecord = {
        id: randomUUID(),
        organizationId: principal.organizationId,
        facilityId: input.facilityId ?? null,
        recipientUserId: input.recipientUserId ?? null,
        patientId: input.patientId ?? null,
        appointmentId: null,
        channel: input.channel,
        status: scheduledAt && scheduledAt > now ? "scheduled" : "pending",
        templateCode: input.templateCode,
        title,
        body,
        payload: { variables: input.variables },
        scheduledAt,
        dedupeKey: input.dedupeKey ?? null,
        attemptCount: 0,
        maxAttempts: 5,
        nextAttemptAt: null,
        lastAttemptAt: null,
        deliveredAt: null,
        failureReason: null,
        recipientAddress,
        critical: input.critical || input.templateCode === "diagnostic_result_critical",
        sentAt: null,
        readAt: null,
        readByUserId: null,
        createdAt: now,
        updatedAt: now,
      };
      const created = await tx.createNotificationFull(notification);
      if (!created) {
        throw new ClinicError(409, "notification already exists for this dedupe key", {
          code: "notification_duplicate",
        });
      }
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: notification.facilityId,
        actorUserId: principal.userId,
        action: "notifications.created",
        entityType: "notification",
        entityId: notification.id,
        after: { channel: input.channel, templateCode: input.templateCode },
        ipAddress: meta.ipAddress ?? null,
        userAgent: meta.userAgent ?? null,
      });
      return this.publicNotification(notification);
    });
  }

  async listNotifications(
    principal: Principal,
    input: NotificationListQuery,
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(
      principal,
      ["reports.read", "exports.manage"],
      input.facilityId ?? null,
    );
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const result = await tx.listNotificationsFull({
        organizationId: principal.organizationId,
        facilityId: input.facilityId,
        patientId: input.patientId,
        channel: input.channel,
        status: input.status,
        templateCode: input.templateCode,
        page: input.page,
        pageSize: input.pageSize,
      });
      return {
        items: result.items.map((n) => this.publicNotification(n)),
        total: result.total,
        page: input.page,
        pageSize: input.pageSize,
      };
    });
  }

  async getNotification(
    principal: Principal,
    notificationId: string,
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const notification = await tx.findNotification(principal.organizationId, notificationId);
      if (!notification) throw new ClinicError(404, "notification not found");
      requireBillingPermission(
        principal,
        ["reports.read", "exports.manage"],
        notification.facilityId,
      );
      const attempts = await tx.listNotificationAttempts(principal.organizationId, notificationId);
      return { ...this.publicNotification(notification), attempts };
    });
  }

  /**
   * Mark one notification read in the centre. Tenant-scoped (another
   * organization's id is a 404, never a leak) and gated like reading
   * the centre (reports.read / exports.manage for its facility).
   * Idempotent: a second call returns the first read state and does
   * not write a duplicate audit row.
   */
  async markNotificationRead(
    principal: Principal,
    notificationId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const notification = await tx.findNotification(principal.organizationId, notificationId);
      if (!notification) throw new ClinicError(404, "notification not found");
      requireBillingPermission(
        principal,
        ["reports.read", "exports.manage"],
        notification.facilityId,
      );
      if (notification.readAt) return this.publicNotification(notification);
      const updated = await tx.updateNotification(principal.organizationId, notificationId, {
        readAt: new Date(),
        readByUserId: principal.userId,
      });
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: notification.facilityId,
        actorUserId: principal.userId,
        action: "notifications.read",
        entityType: "notification",
        entityId: notificationId,
        ipAddress: meta.ipAddress ?? null,
        userAgent: meta.userAgent ?? null,
      });
      return this.publicNotification(updated ?? notification);
    });
  }

  async retryNotification(
    principal: Principal,
    notificationId: string,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    this.requireProcessPermission(principal);
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const notification = await tx.findNotification(principal.organizationId, notificationId);
      if (!notification) throw new ClinicError(404, "notification not found");
      if (!["failed", "suppressed"].includes(notification.status)) {
        throw new ClinicError(409, "only failed or suppressed notifications can be retried", {
          code: "notification_not_retryable",
        });
      }
      const updated = await tx.updateNotification(principal.organizationId, notificationId, {
        status: "pending",
        nextAttemptAt: null,
        failureReason: null,
        attemptCount: notification.status === "suppressed" ? notification.attemptCount : 0,
      });
      await tx.audit({
        organizationId: principal.organizationId,
        facilityId: notification.facilityId,
        actorUserId: principal.userId,
        action: "notifications.retry_requested",
        entityType: "notification",
        entityId: notificationId,
        ipAddress: meta.ipAddress ?? null,
        userAgent: meta.userAgent ?? null,
      });
      return this.publicNotification(updated ?? notification);
    });
  }

  async getPreferences(principal: Principal, patientId: string): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["patients.read", "reports.read"], null, {
      impliedFacilityScope: true,
    });
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const patient = await tx.findPatient(principal.organizationId, patientId);
      if (!patient) throw new ClinicError(404, "patient not found");
      const preferences = await tx.listNotificationPreferences(principal.organizationId, patientId);
      return { patientId, preferences };
    });
  }

  async setPreference(
    principal: Principal,
    patientId: string,
    input: NotificationPreferenceInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    requireBillingPermission(principal, ["patients.update", "reports.read"], null, {
      impliedFacilityScope: true,
    });
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const patient = await tx.findPatient(principal.organizationId, patientId);
      if (!patient) throw new ClinicError(404, "patient not found");
      const now = new Date();
      const preference = await tx.upsertNotificationPreference({
        id: randomUUID(),
        organizationId: principal.organizationId,
        patientId,
        channel: input.channel,
        optedOut: input.optedOut,
        updatedByUserId: principal.userId,
        createdAt: now,
        updatedAt: now,
      });
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "notifications.preference.updated",
        entityType: "patient",
        entityId: patientId,
        after: { channel: input.channel, optedOut: input.optedOut },
        ipAddress: meta.ipAddress ?? null,
        userAgent: meta.userAgent ?? null,
      });
      return { ...preference };
    });
  }

  /**
   * Claim and send due notifications (Phase 5 reminders, Phase 6
   * critical results, payment receipts, manual templates). A worker
   * can call this on a schedule; the endpoint exposes it for admins.
   */
  async processDue(
    principal: Principal,
    input: NotificationProcessInput,
    meta: RequestMeta = {},
  ): Promise<Record<string, unknown>> {
    this.requireProcessPermission(principal);
    const asOf = input.asOf ? new Date(input.asOf) : new Date();
    return this.store.withTenant(principal.organizationId, async (tx) => {
      const due = await tx.listDueNotifications(principal.organizationId, asOf, input.limit);
      const summary = { processed: 0, sent: 0, delivered: 0, failed: 0, suppressed: 0 };
      for (const notification of due) {
        summary.processed += 1;
        const critical =
          notification.critical || notification.templateCode === "diagnostic_result_critical";
        const staffInApp = notification.channel === "in_app" && notification.recipientUserId;
        let optedOut = false;
        if (notification.patientId && !critical && !staffInApp) {
          const preferences = await tx.listNotificationPreferences(
            principal.organizationId,
            notification.patientId,
          );
          optedOut = preferences.some((p) => p.channel === notification.channel && p.optedOut);
        }
        const attemptNumber = notification.attemptCount + 1;
        if (optedOut) {
          await tx.createNotificationAttempt({
            id: randomUUID(),
            organizationId: principal.organizationId,
            notificationId: notification.id,
            attemptNumber,
            status: "suppressed",
            provider: "consent",
            error: "patient opted out of this channel",
            attemptedAt: asOf,
          } satisfies NotificationAttemptRecord);
          await tx.updateNotification(principal.organizationId, notification.id, {
            status: "suppressed",
            attemptCount: attemptNumber,
            lastAttemptAt: asOf,
            failureReason: "patient opted out of this channel",
            nextAttemptAt: null,
          });
          summary.suppressed += 1;
          continue;
        }

        let recipientAddress = notification.recipientAddress;
        if (!recipientAddress && notification.patientId) {
          const patient = await tx.findPatient(principal.organizationId, notification.patientId);
          recipientAddress =
            notification.channel === "sms"
              ? (patient?.phone ?? null)
              : notification.channel === "email"
                ? (patient?.email ?? null)
                : null;
        }
        const adapter =
          this.adapters[notification.channel] ??
          new MemoryNotificationAdapter(notification.channel);
        try {
          if (
            ["sms", "email", "push"].includes(notification.channel) &&
            !recipientAddress &&
            !notification.recipientUserId
          ) {
            throw new Error(`no ${notification.channel} address for recipient`);
          }
          const result = await adapter.send({
            notificationId: notification.id,
            organizationId: notification.organizationId,
            channel: notification.channel,
            templateCode: notification.templateCode,
            title: notification.title,
            body: notification.body,
            recipientAddress,
            recipientUserId: notification.recipientUserId,
            patientId: notification.patientId,
            payload: notification.payload,
          });
          await tx.createNotificationAttempt({
            id: randomUUID(),
            organizationId: principal.organizationId,
            notificationId: notification.id,
            attemptNumber,
            status: result.status,
            provider: adapter.provider,
            error: null,
            attemptedAt: asOf,
          });
          await tx.updateNotification(principal.organizationId, notification.id, {
            status: result.status,
            attemptCount: attemptNumber,
            lastAttemptAt: asOf,
            sentAt: asOf,
            deliveredAt: result.status === "delivered" ? asOf : null,
            failureReason: null,
            nextAttemptAt: null,
            recipientAddress,
          });
          if (result.status === "delivered") summary.delivered += 1;
          else summary.sent += 1;
        } catch (error) {
          const message = error instanceof Error ? error.message : "send failed";
          await tx.createNotificationAttempt({
            id: randomUUID(),
            organizationId: principal.organizationId,
            notificationId: notification.id,
            attemptNumber,
            status: "failed",
            provider: adapter.provider,
            error: message,
            attemptedAt: asOf,
          });
          const exhausted = attemptNumber >= notification.maxAttempts;
          await tx.updateNotification(principal.organizationId, notification.id, {
            status: "failed",
            attemptCount: attemptNumber,
            lastAttemptAt: asOf,
            failureReason: message,
            nextAttemptAt: exhausted
              ? null
              : new Date(asOf.getTime() + retryBackoffMinutes(attemptNumber) * 60_000),
            recipientAddress,
          });
          summary.failed += 1;
        }
      }
      await tx.audit({
        organizationId: principal.organizationId,
        actorUserId: principal.userId,
        action: "notifications.processed",
        entityType: "notification",
        entityId: null,
        after: { ...summary, asOf: asOf.toISOString() },
        ipAddress: meta.ipAddress ?? null,
        userAgent: meta.userAgent ?? null,
      });
      return { asOf, ...summary };
    });
  }
}

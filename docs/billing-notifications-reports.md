# Billing, notifications, reports, audit (Phase 7)

All endpoints are under `/api/v1`, bearer-authenticated, and
deny-by-default. Tenant context always comes from the authenticated
membership. Permissions are facility-scoped where the record belongs
to a facility.

## Permissions (frozen role map, verified — not widened)

| Capability | Permission | Who has it by default |
| --- | --- | --- |
| Service catalog + invoices write | `billing.create` | billing officer, owner |
| Record payment | `payments.record` | billing officer, owner |
| Approve/reject refund | `refunds.approve` | owner (custom roles may add) |
| Invoice/receipt read | `billing.create` / `payments.record` / `reports.read` | billing, admin, director, auditor, owner |
| Dashboard + reports | `reports.read` | admin, director, billing, lab reviewer, auditor, owner |
| Export jobs + data export | `exports.manage` | admin, owner |
| Audit search / audit export | `audit.read` | director, auditor, owner |
| Process notification queue | `exports.manage` or `organization.manage` | admin, owner |

Receptionist has **no** billing permission, so invoice and receipt
reads are 403 for receptionist. A doctor has no `reports.read`, so
doctors cannot open reports at all — there is no silent "own
workload" widening. Billing sees prices, balances and diagnostic
service names on invoice lines, never clinical notes or result
values.

## Money rules

- Integer minor units only; currency is explicit on every record.
- The server calculates all totals. Client-sent totals are not in
  any schema.
- Line tax = round-half-up((line total − line discount) ×
  taxRateBps / 10000), exact integer math. The invoice-level
  discount is post-tax. `total = subtotal − discount + tax`
  (also a database check).
- Invoice numbers (`INV-000001`) are allocated atomically per
  organization at issue; drafts have no number.
- Consultation charges come from the practitioner's fee and
  diagnostic charges from the order-item price snapshot. Each such
  line carries a unique source link, so the same charge cannot be
  billed twice. Voiding an unpaid invoice releases its source
  links so the charge can be re-billed.
- Payments are append-only ledger entries with idempotency keys
  (header `Idempotency-Key` or body). Partial payments are normal;
  **overpayment beyond the balance due is rejected** — there is no
  silent advance/credit.
- Balance due = total + adjustments − (payments − approved
  refunds). A refund therefore reopens the balance; a credit /
  write-off adjustment closes a cancelled-service invoice (status
  becomes `refunded` when fully refunded and closed). A credit
  adjustment can create a patient credit balance, reported as
  `creditBalanceMinor`.
- Void is only allowed before any payment. After payment,
  corrections are refund + adjustment entries; issued lines are
  immutable. Draft edits use optimistic versioning and preserve
  source-linked lines.
- Refunds: request (reserves refundable amount) → approve/reject by
  a **different user** with `refunds.approve`. The requester cannot
  decide their own refund, including the owner. Approved refunds
  are traceable ledger entries with method + return reference.
- Methods: `cash`, `card`, `bank_transfer`, `mobile_banking`
  (bKash/Nagad-style, reference text), `other_local`, `other`.
- Receipt endpoint returns structured print/share data (clinic
  header, patient, lines, payments, approved refunds, adjustments,
  balance, paid stamp). No clinical content.

## Endpoints (billing)

- `POST/GET /billing/services`, `PATCH /billing/services/:id`
- `POST/GET /billing/invoices`, `GET/PATCH /billing/invoices/:id`
- `POST /billing/invoices/:id/issue|void|adjustments|payments|refunds`
- `GET /billing/invoices/:id/receipt|refunds`
- `POST /billing/refunds/:refundId/approve|reject`

## Notifications

- Adapters per channel: `in_app`, `sms`, `email`, `push`. Default
  is console/memory (nothing leaves the machine). Setting
  `NOTIFICATION_WEBHOOK_URL` switches sms/email/push to an HTTP
  webhook adapter (POST JSON, optional
  `NOTIFICATION_WEBHOOK_TOKEN` bearer) for a provider gateway. No
  real provider credentials are stored; tests never send for real.
- Templates: `appointment_reminder`, `queue_called`,
  `result_ready`, `payment_receipt`, `diagnostic_result_critical`.
  SMS/email bodies never contain clinical detail. Payment recording
  queues a generic `payment_receipt` notification automatically.
- `POST /notifications/process-due` claims due scheduled/pending/
  retry rows (Phase 5 reminders, Phase 6 critical results, payment
  receipts) and sends through adapters. Delivery status:
  `pending/scheduled → sent|delivered|failed|suppressed`, with a
  per-attempt failure log (`GET /notifications/:id`).
- Retry: failures reschedule with backoff 1m/5m/15m/60m up to
  `maxAttempts` (5). `POST /notifications/:id/retry` re-queues a
  failed/suppressed notification (`exports.manage` or
  `organization.manage`).
- Centre read state: `read_at`/`read_by_user_id` (migration `0008`),
  null = unread. `POST /notifications/:id/mark-read` marks one read —
  tenant-scoped, gated like listing the centre (`reports.read` or
  `exports.manage` for its facility), idempotent, audited as
  `notifications.read` on the first transition only.
- Consent/opt-out is per patient + channel
  (`GET/PUT /notifications/preferences/:patientId`). An opted-out
  channel is suppressed at send time — except critical clinical
  in-app notifications to staff, which are never suppressed.

## Dashboard and reports

Dates are facility-local (organization timezone without a facility
filter) converted to UTC ranges.

- `GET /dashboard?facilityId&date` — appointments by status,
  no-shows, queue by status + average wait, consultations
  completed, revenue collected today, outstanding balance.
- `GET /reports/revenue` — by day/method/currency plus category
  totals, invoiced total and outstanding.
- `GET /reports/no-show` — by practitioner/day.
- `GET /reports/workload` — consultations + completed appointments
  per practitioner.
- `GET /reports/queue-wait` — entries, average/max wait, average
  service time per day.

Aggregations run over bounded store queries (appointment/encounter
list caps apply); for very large clinics the invoice list endpoint
remains the exact source.

## Export jobs, audit, data export

- `POST /reports/exports` creates a `pending` job
  (`revenue|no_show|workload|queue_wait|audit`, `csv|json`);
  `POST /reports/exports/:id/process` runs it
  (`pending → processing → completed|failed`, 1 MB content cap);
  `GET /reports/exports/:id/download` returns the content.
  Audit exports additionally require `audit.read`.
- `GET /audit` searches by actor/action/entity/facility/date with
  pagination. Secret-looking keys are stripped from payloads.
- Data export: `POST /data-exports` (patient or organization
  scope) → a different user approves/rejects → bundle generated →
  `GET /data-exports/:id/download`. Clinical content (blood group,
  note content, prescription items) is included only when the
  approver has `encounters.read`. The organization bundle is a
  bounded summary, not a full database dump. Every step is audited.

## Honest limits

- No real email/SMS/push provider is configured; the webhook
  adapter is the integration point and is untested against a live
  gateway.
- Notification processing is pull-based (`process-due`); a
  scheduled worker must call it in deployment (Phase 10).
- Export content is stored on the job row (1 MB cap) and downloaded
  through the authenticated endpoint, not object storage.
- Refund approval needs a second person with `refunds.approve`;
  by default only the owner has it, so a clinic should assign it
  to a senior role before go-live.

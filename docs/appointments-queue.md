# Appointments and live queue (Phase 5)

Backend API for booking, walk-ins, check-in tokens and the live
waiting-room queue. The Flutter application consumes this in
Phases 8-9. Tenant context always comes from the authenticated
membership; no client-supplied organization id is accepted.

## Permissions

- `appointments.manage` — slots, book, walk-in, reschedule, cancel,
  confirm, no-show, appointment reads/reports. Facility-scoped
  grants work where the route carries a facility id, and by-id
  routes check the permission against the appointment's facility.
- `queue.manage` — check-in, queue staff view, call-next, recall,
  skip, serving, complete.
- Waiting-room display needs `queue.manage` or
  `appointments.manage` for the facility.
- `reasonDetail` is a restricted clinical field: only principals
  with `encounters.read` (doctor/nurse/medical director/owner)
  receive it. Receptionist and billing see booking basics only.

## Endpoints (all `/api/v1`, bearer auth)

| Method | Path | Notes |
|---|---|---|
| GET | `/appointments/slots?practitionerId&facilityId&from&to` | Facility-local sessions/slots converted to UTC; booked slots and capacity marked |
| POST | `/appointments` | Book; `Idempotency-Key` header or `idempotencyKey` body field for retry-safe creation |
| POST | `/appointments/walk-in` | Facility-local today; `checkInImmediately` (default true) returns the queue token in the same call |
| GET | `/appointments?facilityId&practitionerId&patientId&status&date&from&to&page&pageSize` | `date` is facility-local when `facilityId` is given |
| GET | `/appointments/:id` | Appointment + status history + reminders + active queue entry + patient no-show count |
| POST | `/appointments/:id/confirm` | `requested -> confirmed`; schedules reminders |
| POST | `/appointments/:id/reschedule` | Requested/confirmed only; old/new times kept in history metadata |
| POST | `/appointments/:id/cancel` | Cancels queue entry + scheduled reminders |
| POST | `/appointments/:id/no-show` | From confirmed/checked-in; tracked in history, audit and report |
| POST | `/appointments/:id/check-in` | Creates practitioner-day queue if needed; atomic token |
| GET | `/appointments/reports/no-show?facilityId&practitionerId&from&to` | Counts per practitioner per facility-local day |
| GET | `/queues?facilityId&practitionerId&date` | Staff view with patient names (default date: facility today) |
| GET | `/queues/:id` | Staff view of one queue |
| GET | `/queues/display?facilityId&practitionerId&date` | Privacy-safe display (see below) |
| GET | `/queues/:id/display` | Privacy-safe display for one queue |
| POST | `/queues/:id/call-next` | Highest priority, then lowest token; waiting before skipped |
| POST | `/queues/entries/:entryId/recall` | Called/skipped -> called again; `recallCount` increments |
| POST | `/queues/entries/:entryId/skip` | Waiting/called -> skipped (parked, never lost) |
| POST | `/queues/entries/:entryId/serving` | Appointment -> `in_progress`; one serving patient per queue |
| POST | `/queues/entries/:entryId/complete` | Appointment -> `completed` |

## Booking rules

- Practitioner must be assigned to the facility and active.
- The slot must sit inside a published availability session for
  that facility-local day, minus leave/holiday/exception blocks,
  unless `availabilityOverride: true` (audited). Walk-ins may
  arrive outside published sessions; capacity still applies.
- Session capacity is `min(slot count, session maxPatients,
  capacity-rule maxPerSession, maxPerDay - bookedThatDay)`.
  A full session rejects with `409 capacity_full` unless
  `capacityOverride: true` (audited).
- Overlap for the same practitioner is rejected with 409 in the
  service/store and by the PostgreSQL GiST exclusion constraint
  `appointments_practitioner_no_overlap` as the final backstop.
- Appointment times are UTC ISO strings on the wire. Availability
  is facility-local wall time; slot responses carry both.
- Repeating a create with the same idempotency key returns the
  original appointment with `idempotentReplay: true` instead of
  double-booking on unstable networks.

## Lifecycle

```text
requested -> confirmed -> checked_in -> in_progress -> completed
     \           \             \
      cancelled   cancelled     cancelled / no_show
confirmed -> no_show
```

Invalid moves return `409 {code: "invalid_transition"}`. Every
move writes `appointment_status_history` (append-only; reschedule
old/new times in `metadata`) and an audit event
(`appointment.created/confirmed/rescheduled/cancelled/no_show/
walk_in_created`, `queue.checked_in/called/recalled/skipped/
serving/completed/cancelled`).

## Queue and tokens

- One queue per facility + practitioner + facility-local service
  date (the appointment's local date), created on first check-in.
  Room comes from the appointment or the practitioner assignment.
- Token numbers are allocated atomically per queue
  (`queue_token_sequences` upsert inside the check-in transaction),
  unique per facility/day/queue in the database. Duplicate
  check-in is rejected; one active entry per appointment is also
  a database constraint.
- Queue entry statuses: `waiting -> called -> serving ->
  completed`, plus `skipped` and `cancelled`. Call-next picks
  waiting entries first (priority desc, token asc), then skipped
  entries, so a skipped patient returns instead of disappearing.
- Only one entry per queue may be `serving` at a time.

## Privacy-safe waiting-room display

Display responses and display WebSocket payloads contain only
token numbers, entry status, practitioner display name, room name
and service date. No patient name, phone, patient number or
clinical data is ever included; tests assert this. Staff payloads
(queue staff view, staff WebSocket audience) include patient name
and patient number for authorized staff only.

## WebSocket queue synchronisation

Plain WebSocket (`ws` package, standard protocol — the Flutter
client needs no socket.io dependency):

```text
Connect:   ws://host/api/v1/queue/stream?token=<accessToken>
           (Authorization: Bearer header also accepted)
Subscribe: {"type":"subscribe","facilityId":"<uuid>",
            "queueId":"<uuid, optional>","audience":"staff"|"display"}
Ping:      {"type":"ping"}  ->  {"type":"pong"}
Events:    {"type":"queue.updated","action":"checked_in|called|
            recalled|skipped|serving|completed|cancelled",
            "facilityId":"...","queueId":"...","at":"<iso>", ...}
```

- Auth is verified on connect (access token + live
  session/membership, same as HTTP; close code 4401 when invalid)
  and per subscription: staff audience needs `queue.manage` for
  the facility; display audience needs `queue.manage` or
  `appointments.manage`.
- Subscriptions are scoped to the principal's organization +
  facility (+ optional queue). Events from another organization
  are never delivered.
- Events publish after the database transaction commits.
- The event bus is in-process for the MVP single-instance API;
  multi-instance fan-out (Redis pub/sub) is a Phase 10 concern.

## Reminders

- On confirm (including booking directly as confirmed), reminder
  rows are scheduled in `notifications` with status `scheduled`,
  default offsets 24 hours and 2 hours before start
  (`reminderOffsetsMinutes` on create/reschedule overrides).
  Past offsets are skipped. Channel is SMS when the patient has a
  phone, else email, else in-app. Reminder text contains no
  clinical detail.
- Reschedule cancels still-scheduled reminders and schedules new
  ones; cancel/no-show/complete cancel them. Dedupe keys make
  retries safe.
- Nothing is sent in Phase 5: delivery adapters, retry/failure
  logs and consent/opt-out are Phase 7.

## Data notes (migration 0005)

`reason_category`/`reason_detail`/`priority`/`idempotency_key` on
appointments, `metadata` on status history, `room_id` + one-queue-
per-practitioner-day on queues, `recall_count`/`serving_at`/
`skipped_at` + one-active-entry-per-appointment on queue entries,
`queue_token_sequences` (RLS tenant table), and
`appointment_id`/`dedupe_key` + `scheduled`/`cancelled` statuses
on notifications.

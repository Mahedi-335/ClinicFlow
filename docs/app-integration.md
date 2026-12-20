# ClinicFlow App Integration (Phase 9)

The Flutter application now talks to the real NestJS API. Demo mode
remains as an explicit, labelled fallback; it is never silently
mixed with live data.

## Live vs demo mode

| Mode | How | Behaviour |
| --- | --- | --- |
| Live (default run) | `flutter run` or `--dart-define=API_BASE_URL=http://HOST:3000` | Real login/MFA, secure token storage, permission-filtered navigation, live repositories, queue WebSocket |
| Demo | `--dart-define=DEMO_MODE=true` or empty `API_BASE_URL` | Labelled demo data + role switcher for UI judgement; no network |

`API_BASE_URL` is the API origin. The default
`http://10.0.2.2:3000` reaches the PC from the Android emulator.
For a physical phone on the same Wi-Fi, use the PC's LAN IP, for
example `--dart-define=API_BASE_URL=http://192.168.1.20:3000`, and
make sure the API listens on the LAN and the firewall allows port
3000.

## Run it (emulator or phone)

```bash
# Terminal 1 — API in local demo memory mode (data resets on restart)
npm install
npm run build
AUTH_STORE=memory DOCUMENT_STORAGE=memory PORT=3000 \
  node services/api/dist/main.js
# (PowerShell: $env:AUTH_STORE='memory'; $env:PORT='3000'; node services/api/dist/main.js)

# Terminal 2 — app
cd apps/mobile
flutter pub get
flutter run                                            # emulator
flutter run --dart-define=API_BASE_URL=http://<PC-LAN-IP>:3000   # phone
flutter run --dart-define=DEMO_MODE=true               # demo UI only
```

First live run: tap **Set up a new clinic**, create the organization
+ owner + first facility, and you land in the app as owner. Invite
receptionist/doctor/nurse/billing staff from **More → Staff & roles**;
invitation tokens are emailed by the configured provider (console
log in local memory mode). For real clinic data use PostgreSQL
(`DATABASE_URL`) instead of memory mode — see `docs/database.md`.

## Architecture

- `lib/core/api/clinicflow_api_client.dart` — JSON client: bearer
  auth, single-flight refresh-on-401 with token rotation, timeout,
  bounded retry with backoff **only** for idempotent requests (GETs
  and idempotency-keyed appointment/payment POSTs). Unsafe calls are
  never auto-retried. Errors keep backend codes
  (`duplicate_patient_warning`, allergy, conflict) for dialogs.
- `lib/core/session/session.dart` — tokens + organization slug +
  facility in `flutter_secure_storage` (Android Keystore), session
  restore on start, login/MFA/register-organization/facility-wizard,
  logout revokes server-side and clears storage. Tokens are never
  logged. `GET /auth/me` permissions (facility-scoped) drive
  navigation and actions; the demo role switcher exists only in
  demo mode. Multiple facilities get a picker in the header.
- `lib/core/repositories/api_repositories.dart` — real repositories
  mapping backend JSON onto the Phase 8 models: patients
  (search/register duplicate-409 flow/profile/clinical), practitioners
  + slots, appointments (book/walk-in/confirm/reschedule/cancel/
  no-show/check-in), queues (call-next/recall/skip/serving/complete/
  privacy-safe display), encounters/vitals/note draft-sign-amend,
  prescriptions (allergy confirm/sign/print-data), diagnostics
  (catalog/orders/collect/processing/result/authorize), billing
  (services/invoices/issue/payments/refunds/receipt), dashboard/
  reports, staff/departments/rooms, notifications.
- `lib/core/api/queue_socket.dart` — WebSocket to
  `/api/v1/queue/stream?token=…`, staff/display subscription,
  reconnect with capped exponential backoff, connection chip in the
  header and queue screen. Display payloads stay privacy-safe
  (tokens only) as enforced by the backend.
- `lib/core/session/clinic_data.dart` — live data hub: loads only
  role-permitted lists, caches last dashboard/queue/patients for
  offline display, tracks online/offline from real request outcomes,
  refreshes queue/appointments on socket events.

## Role workflows

- **Receptionist:** register patient (duplicate warning dialog),
  book/walk-in, confirm, check-in with token, queue call/recall/skip.
- **Doctor:** call patient, start consultation from serving queue
  entry, vitals, note draft autosave → sign → amend (original
  preserved), prescription builder with allergy confirmation,
  diagnostics ordering, follow-up in care plan.
- **Nurse:** queue + patients + vitals/clinical support within
  `encounters.read/create`; no prescribing/billing.
- **Administrator/owner:** dashboard, reports, staff invitations,
  departments/rooms, billing oversight.
- **Billing:** invoices, partial payments, refund requests, receipts;
  no clinical access.

## Offline behaviour

- Offline banner/chip + last-known dashboard/queue/patients.
- Note, prescription and patient-registration drafts survive app
  restart (secure storage).
- Only safe actions queue offline: **check-in** (duplicate check-in
  is rejected server-side) and **payment** (idempotency key). They
  show as pending and sync automatically; everything else fails with
  a clear message instead of pretending.

## Push notifications — honest gap

The in-app notification centre (**More → Notifications**) is wired
to `GET /notifications`, with unread dots, mark-read
(`POST /notifications/:id/mark-read`) and retry on failed items
(`POST /notifications/:id/retry`, shown only to roles that may retry).
Demo mode shows clearly labelled local demo notifications where the
same actions work on-device only. Real phone push is **not** done: there is
no Firebase project or credentials yet, and this build does not fake
FCM. To finish it, Mahedi must provide a Firebase project with
`google-services.json` (and the backend needs a device-token
endpoint + FCM sender). The client stub
`ApiRepositories.registerDeviceToken` documents the seam.

## Backend fix found by integration

`AUTH_STORE=memory` demo mode was broken for clinic flows: the
memory clinic store never saw organizations/facilities created
through the auth store, so assignment/availability/slots/billing/
dashboard returned "facility not found" for a facility
`GET /facilities` had just returned. Fixed by sharing the auth
registry into `MemoryClinicStore` (organizations, facilities,
departments, rooms). PostgreSQL mode was unaffected.

Facility-scoped invites now work for core flows: org-level routes
(patient registry, practitioner list, diagnostic catalog,
notification preferences) accept an optional `facilityId` that
must match the staff member's grant, and a single-facility grant
implies its facility when none is sent (see docs/auth.md). The
app sends its selected facility on patient search/registration,
and the staff invite form can pick one facility or "All
facilities" (organization-wide, the default). Remaining limit:
the patient registry is organization-shared, so scoped staff see
registry basics organization-wide; facility-partitioned lists
(billing, encounters, reports, notifications) still need an
explicit facility id, and administration/exports remain
organization-wide only.

## Proof

- `node scripts/e2e-phase9.mjs` — spawns the API in memory mode and
  runs the exact client flows over HTTP: register org/owner,
  invite+accept receptionist/doctor, patient + duplicate warning,
  practitioner/availability, slots, book + idempotent replay,
  confirm, check-in token, queue call-next/serving, encounter,
  vitals, note draft/sign, allergy prescription warning → confirm →
  sign → print-data, diagnostics order/collect/processing/result/
  self-authorize 403/different-user authorize, invoice/issue/
  partial payment + replay/receipt, dashboard, notifications.
  Result at Phase 9 build: **E2E 48/48 PASS**.
- This is API-level proof, **not** a real-phone test. The
  real-phone checklist item stays open for Mahedi's phone run using
  the commands above.

# ClinicFlow

Multi-tenant healthcare management platform for clinics: a premium
Flutter Android application backed by a NestJS API. Web frontend is
skipped for now; the application is the only client.

> Status: Phases 0–10 built on `dev` (backend, premium Flutter app,
> live integration, hardening/backup/pilot prep). Progress is counted
> in `docs/phase-plan.md`. `main` stays untouched until Mahedi tests
> on a real phone and approves the release merge.

## Repository shape

```text
ClinicFlow/
  apps/mobile/       Flutter Android application (doctor, receptionist,
                     nurse, administrator role shell)
  services/api/      NestJS API, WebSocket gateway and workers
  packages/shared/   Shared types, permission codes, validation schemas
  docs/              Architecture decisions, product scope, phase plan,
                     exported OpenAPI contract
  infra/docker/      Local PostgreSQL, Redis, object storage (MinIO)
```

## Prerequisites

- Node.js 20+ and npm
- Docker with Compose, for local PostgreSQL, Redis and object storage
- Flutter SDK, for the Android application

## Run locally

One command for infrastructure plus API:

```bash
npm install
npm run start:local
```

Then check the API:

```bash
curl http://localhost:3000/api/v1/health
# OpenAPI docs: http://localhost:3000/api/docs
```

Run the Android application (Flutter 3.44.6):

```bash
cd apps/mobile
flutter pub get
flutter run   # live, emulator default http://10.0.2.2:3000
flutter run --dart-define=API_BASE_URL=http://<PC-LAN-IP>:3000  # real phone
flutter run --dart-define=DEMO_MODE=true  # labelled demo data only
flutter analyze
flutter test
```

Phase 8 is the premium application UI and Phase 9 connects it to the
live API: real login/MFA and clinic registration, secure token
storage with refresh rotation, permission-filtered role navigation
(role switcher exists only in labelled demo mode), live patients /
appointments / queue / consultation / prescription / diagnostics /
billing / reports / staff, queue WebSocket sync, offline drafts and
cache, and safe queued check-in/payment. In-app notifications are
live; phone push still needs a Firebase project from the clinic
owner and is not faked. Full run instructions (emulator + real
phone), architecture and honest gaps: `docs/app-integration.md`.
Screenshot contact sheet: `docs/app-screenshots/contact-sheet.png`.

Quick live demo without Docker (data resets on API restart):

```bash
npm install && npm run build
AUTH_STORE=memory DOCUMENT_STORAGE=memory PORT=3000 \
  node services/api/dist/main.js
# then in apps/mobile: flutter run
# first run: "Set up a new clinic" creates organization + owner
node scripts/e2e-phase9.mjs   # API-level end-to-end proof, 48 checks
```

If the Android scaffold needs regenerating on your Flutter version:

```bash
cd apps/mobile
flutter create --platforms=android .
```

## Database

PostgreSQL + Drizzle ORM, multi-tenant with composite foreign keys
and forced Row-Level Security on every tenant table. Full details,
database roles and safety rules: `docs/database.md`.

```bash
npm run infra:up          # local PostgreSQL, Redis, object storage
npm run db:migrate        # apply SQL migrations (migrator DATABASE_URL)
npm run db:seed           # system roles/permissions only, idempotent
npm run test:integration  # cross-tenant RLS tests (needs DATABASE_URL)
```

## Auth, organization setup and RBAC

Phase 3 API: register organization + owner, login with organization
slug, rotating refresh tokens with reuse detection, password reset,
invitations, TOTP MFA, facility setup wizard, departments/rooms,
module toggles, and a deny-by-default backend permission guard with
facility-scoped roles. Full flows, security decisions and env vars:
`docs/auth.md`.

```bash
# after infra:up + db:migrate + db:seed, with DATABASE_URL set:
npm run dev:api
curl -X POST localhost:3000/api/v1/auth/register-organization \
  -H 'content-type: application/json' \
  -d '{"organizationName":"Sunrise Clinic","organizationSlug":"sunrise",
       "ownerDisplayName":"Owner","ownerEmail":"owner@example.com",
       "ownerPassword":"correct-horse-10"}'
```

Without `DATABASE_URL` the auth endpoints fail closed with 503;
`AUTH_STORE=memory` runs them in-memory for local demos only.
Production requires `AUTH_JWT_SECRET` and `AUTH_ENCRYPTION_KEY`
(see `.env.example`); never commit real values.

## Patients, practitioners and scheduling setup

Phase 4 API: patient registration with sequential organization
patient numbers (`P-000001`), duplicate warning without auto-merge,
indexed search (name/phone/patient number/identifier), profiles with
contacts/emergency contact, allergies/conditions/medical history
behind restricted-field permission checks (receptionist and billing
never see clinical fields), private patient documents with signed
short-lived download URLs and access logs, practitioner profiles and
credentials, facility/department/room assignment, weekly availability,
leave/holiday/exceptions, capacity rules, and an availability-slots
query for Phase 5 appointments. Details: `docs/patients-practitioners.md`.

## Appointments and live queue

Phase 5 API: available slots in facility-local time converted to
UTC, booking with conflict/capacity/leave rejection and audited
overrides, idempotent creation for unstable networks, walk-ins
with immediate check-in, reschedule/cancel with history, atomic
queue tokens, call-next/recall/skip/serving/complete,
privacy-safe waiting-room display (tokens only, never patient
identity), WebSocket queue synchronisation with staff/display
audiences, no-show tracking/report, and scheduled appointment
reminders (sending arrives with Phase 7 adapters). Details:
`docs/appointments-queue.md`.

## Consultation, prescription and diagnostics

Phase 6 API: encounter start from a checked-in appointment or a
serving queue entry with a doctor workspace read (allergies,
conditions, history, previous encounters), vitals observation sets
with server-computed BMI, draft/sign/amend clinical notes where a
signed note is never overwritten, a prescription builder with
structured medication items, allergy warnings that need explicit
prescriber confirmation, sequential prescription numbers at
signing, signed-version amendments and structured print/export
data, plus diagnostics catalog, orders, specimen
collect/process flow, result entry separate from authorization
(the authorizer cannot be the enterer), result amendment history,
and critical-result notification records (sending is Phase 7).
Receptionist and billing get 403 on all clinical endpoints.
Details: `docs/consultation-prescription-diagnostics.md`.

## Billing, notifications, reports and audit

Phase 7 API: service catalog, server-calculated invoices (integer
minor units, per-line tax rounded half up, post-tax invoice
discount) pulling consultation and diagnostic charges with
double-billing source links, sequential invoice numbers at issue,
partial payments with idempotency and overpayment rejection,
receipt print data, refund request/approval by a different user,
credit/debit adjustments, and cash/card/bank/mobile-banking/local
payment methods. Notifications send through email/SMS/push/in-app
adapters (console/memory by default, HTTP webhook when
`NOTIFICATION_WEBHOOK_URL` is set) with delivery status, attempt
failure logs, backoff retry and per-patient channel opt-out;
critical staff in-app alerts are never suppressed. Daily dashboard
aggregates, revenue/no-show/workload/queue-wait reports, async CSV/
JSON export jobs, audit search with secret stripping, and
approval-gated patient/organization data export bundles complete
the phase. Receptionist has no billing permission; billing never
sees clinical notes or results. Details:
`docs/billing-notifications-reports.md`.

## Hardening, backup and pilot prep

Phase 10: security headers, CORS allowlist, body-size limits,
rate limiting with credential lockout, production secret checks
(fail-closed boot), safe error responses, document upload
magic-byte validation, consolidated cross-tenant/permission
regression suite, encrypted backup/restore scripts with a recorded
local drill, performance check against PRD targets, pilot demo
seed, notification worker, deployment runbook and rollback plan.
Honest limits (external pentest, real providers, Firebase push,
real-phone test) are listed in `docs/security-review.md` and
`docs/deployment-runbook.md`.

```bash
npm run scan:deps        # npm audit + outdated (needs registry access)
npm run perf:test        # local p50/p95 vs PRD target
npm run restore:drill    # backup/restore drill with timings
PILOT_OWNER_PASSWORD=... npm run seed:pilot   # demo clinic via API
npm run worker:notifications                  # reminder/result sender
bash scripts/backup-db.sh                     # encrypted pg_dump
```

## Checks

```bash
npm run check       # format check, lint, typecheck, tests, build
npm run smoke:api   # boot built API, verify /health and OpenAPI
npm run openapi:export
cd apps/mobile && flutter analyze && flutter test
```

## Environment

Copy `.env.example` to `.env` for local values. The example values are
throwaway local-development defaults, never production secrets. Real
`.env` files are git-ignored and must never be committed.

## Safety rules

- Tenant context comes from authenticated membership, never from a
  client-supplied organization id.
- Backend permission checks on every protected route; hiding a button
  in the app is never security.
- No real patient data in development, tests, screenshots or seed data.
- No autonomous diagnosis, treatment or prescription approval.

See `docs/architecture-decisions.md`, `docs/product-scope.md` and
`docs/phase-plan.md` for the full plan.

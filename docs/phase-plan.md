# ClinicFlow — Step Forward: Architecture Decision + Phase Plan

**Repository:** Mahedi-335/ClinicFlow (private, `main` + `dev`)
**Working rule:** Build in `dev` only. One phase, one push, simple human commit line, wait for CI, fix CI before next phase. `main` stays untouched until Mahedi says release/merge.
**Source specs:** PRD v1.0, Database Architecture Specification, UI Architecture Specification

## Recommended stack — decision for Mahedi to approve

| Part | Choice | Why |
|---|---|---|
| Backend API | NestJS + TypeScript, modular monolith | Strong modules for RBAC/audit, no microservice complexity in MVP; backend stays because the application needs multi-tenant clinic data, appointments, queue, billing and audit |
| Database | PostgreSQL + Drizzle ORM + SQL migrations | Real RLS, constraints, exclusion checks for appointment conflicts; migrations stay readable SQL |
| Cache/queue/realtime | Redis + BullMQ + WebSocket gateway | Queue display sync, notifications, report jobs |
| Web clinic app | **Skipped for now** | Mahedi decision, 20 Dec 2026: work for the application only; web can be added later against the same API |
| Android application | Flutter + GetX | Mahedi's strongest mobile stack; premium role-specific application is the only client in this build |
| Patient app | Later release, Flutter | PRD puts patient portal in Release 2; medicine/appointment patient side connects then |
| Documents | Private S3-compatible object storage | Prescriptions/reports never stored as DB blobs; signed short-lived URLs only |
| Auth | Email/password Argon2id, rotating refresh tokens, TOTP MFA | Clinic-grade sessions without depending on a third-party identity vendor in MVP |
| Tests/CI | Vitest, Flutter tests, GitHub Actions | Definition of Done from PRD enforced per phase |
| Deployment | Docker, managed PostgreSQL, encrypted backups | Pilot-ready without Kubernetes cost/complexity |

### Architecture rules locked from the specs

- Every tenant-owned row carries `organization_id`; facility rows also carry `facility_id`.
- Tenant context comes from authenticated membership, never from a client-supplied organization id.
- PostgreSQL Row-Level Security plus backend permission checks; hiding a button is never security.
- Clinical notes and signed prescriptions are versioned/amended, never silently overwritten.
- Money uses integer minor units; invoice totals are server-calculated; payments/refunds are traceable ledger entries.
- Appointment overlap and queue token uniqueness are enforced transactionally in the database, not only in app code.
- Audit log is append-only; sensitive reads and break-glass access are audited.
- No autonomous diagnosis, treatment, prescription approval, or unsupervised medication change.

## Monorepo shape for first push

```text
ClinicFlow/
  apps/
    mobile/       Flutter Android application (only client for now)
  services/
    api/          NestJS API + WebSocket + workers
  packages/
    shared/       Shared types, permission codes, validation schemas
  docs/
    prd.md
    database-architecture.md
    ui-architecture.md
    architecture-decisions.md
    phase-plan.md
  infra/
    docker/       Local PostgreSQL/Redis/object-storage compose
  .github/workflows/  CI (added through a route that can edit workflow files)
```

## Markable phase checklist — 138 items

### Phase 0 — Decisions and spec lock (10)

- [x] Stack approved by Mahedi
- [x] Monorepo shape approved
- [ ] PRD saved into repo docs
- [ ] Database architecture saved into repo docs
- [ ] UI architecture saved into repo docs
- [x] Architecture decisions recorded
- [x] MVP scope frozen to PRD Release 1
- [x] Permission code list frozen
- [ ] Naming, timezone, currency, locale defaults recorded
- [x] Phase plan and progress counting rule committed to dev

### Phase 1 — Monorepo, tooling, CI, local infra (12)

- [x] Workspace package manager and shared TypeScript config
- [x] NestJS API skeleton with health endpoint
- [ ] OpenAPI contract and generated mobile API client
- [x] Flutter mobile skeleton with role shell
- [x] Shared package for types/permissions/schemas
- [x] Docker compose: PostgreSQL, Redis, object storage
- [x] Environment example files with no secrets
- [x] Lint, format, typecheck scripts
- [x] Unit test runners wired
- [x] CI workflow running lint/typecheck/tests
- [x] README with local run instructions
- [ ] One-command local startup verified

### Phase 2 — Database schema, migrations, tenant isolation (14)

- [x] Organizations and facilities tables
- [x] Users, memberships, roles, permissions tables
- [x] Patients, contacts, identifiers tables
- [x] Practitioners, departments, rooms, availability tables
- [x] Appointments and status history tables
- [x] Queues and queue entries tables
- [x] Encounters, observations, clinical notes tables
- [x] Prescriptions and prescription items tables
- [x] Diagnostic orders, results, catalog tables
- [x] Invoices, items, payments, refunds tables
- [x] Documents, notifications, audit logs tables
- [x] Tenant-scoped unique constraints and foreign keys
- [x] Row-Level Security policies
- [x] Cross-tenant isolation integration tests

### Phase 3 — Auth, organization setup, RBAC (14)

- [x] Register organization and owner
- [x] Login/logout with secure sessions
- [x] Refresh token rotation and revocation
- [x] Password reset flow
- [x] TOTP MFA enrolment and verification
- [x] User invitation and activation
- [x] Account suspension and access revocation
- [x] System roles and permission seeding
- [x] Organization role assignment, facility-scoped
- [x] Backend permission guard on every protected route
- [x] Facility setup wizard API
- [x] Departments and rooms management API
- [x] Module enable/disable configuration
- [x] Auth and permission audit events

### Phase 4 — Patients, practitioners, scheduling setup (12)

- [x] Patient registration with organization patient number
- [x] Patient search with indexed lookup
- [x] Duplicate patient warning without auto-merge
- [x] Patient profile, contacts, emergency contact
- [x] Allergies, conditions, medical history
- [x] Patient documents upload to private storage
- [x] Practitioner profiles and credentials
- [x] Practitioner facility/department/room assignment
- [x] Weekly availability and consultation duration
- [x] Leave, holiday, and exception handling
- [x] Capacity rules per practitioner/facility
- [x] Restricted-field permission checks

### Phase 5 — Appointments and live queue (12)

- [x] Available slot calculation
- [x] Create appointment with conflict rejection
- [x] Walk-in appointment creation
- [x] Reschedule and cancel with history
- [x] Appointment status lifecycle
- [x] Check-in creates queue entry
- [x] Atomic token number generation
- [x] Call next, recall, skip, serving, complete
- [x] Privacy-safe waiting-room display data
- [x] WebSocket queue synchronisation
- [x] No-show tracking
- [x] Appointment reminder scheduling

### Phase 6 — Consultation, prescription, diagnostics (14)

- [x] Encounter start from appointment/queue
- [x] Chief complaint, symptoms, history capture
- [x] Vital signs observations
- [x] Examination, assessment, care plan notes
- [x] Draft vs finalized note states
- [x] Sign/finalize with version preservation
- [x] Amendment workflow preserving original
- [x] Prescription builder API
- [x] Medication items: dosage, route, frequency, duration
- [x] Signed prescription versioning and print/export data
- [x] Diagnostic order creation
- [x] Specimen and processing status flow
- [x] Result entry separate from result authorization
- [x] Result amendment history and notification

### Phase 7 — Billing, notifications, reports, audit (12)

- [x] Service catalog and consultation/diagnostic charges
- [x] Server-calculated invoices with tax/discount
- [x] Partial payments and outstanding balance
- [x] Receipt generation data
- [x] Refund approval with traceable entries
- [x] Cash/card/bank/local payment methods
- [x] Email/SMS/push notification adapters with delivery status
- [x] Notification retry, failure log, consent/opt-out
- [x] Daily operations dashboard aggregates
- [x] Revenue, no-show, workload, queue reports
- [x] Async report export jobs
- [x] Audit search and data export request handling

### Phase 8 — Premium Flutter application UI (16)

- [x] Premium app icon, splash, navy/teal design system
- [x] Login, MFA, organization setup screens
- [x] Role-based navigation: doctor, receptionist, nurse, administrator
- [x] Dashboard: today appointments, queue, consultations, revenue, balances
- [x] Patient directory, search, registration, duplicate warning
- [x] Patient profile chronological timeline
- [x] Appointment calendar and booking/reschedule/cancel/check-in
- [x] Queue management and privacy-safe waiting display mode
- [x] Doctor workspace: history, complaint, vitals, notes, care plan
- [x] Prescription builder with preview, sign, print/share export
- [x] Diagnostics orders, specimen, result entry/review screens
- [x] Billing, partial payment, refund approval, receipt screens
- [x] Reports, staff, departments, rooms, settings screens
- [x] Bangla + English, large-text and accessibility support
- [x] Empty/loading/error/permission/offline states everywhere
- [x] Phone screenshot contact sheet checked; no basic/cheap screen passes

### Phase 9 — Application integration and role workflows (10)

- [x] Mobile API integration with secure token storage
- [x] Role-specific home and permission-filtered actions
- [x] Receptionist workflow: register, book, check-in, queue
- [x] Doctor workflow: call patient, consult, prescribe, follow-up
- [x] Nurse authorized clinical support workflow
- [x] Administrator operations and reports workflow
- [x] Live queue WebSocket synchronisation in app
- [ ] Push notifications for queue, reminders, results — in-app centre live; FCM needs Mahedi's Firebase project (google-services.json), not faked
- [x] Unstable-network retry, draft saving, clear offline states
- [ ] Real-phone end-to-end workflow test — API-level e2e 48/48 proven (scripts/e2e-phase9.mjs); phone run instructions in docs/app-integration.md

### Phase 10 — Hardening, backup, pilot release (12)

- [x] Security headers, rate limiting, secret management review
- [x] Dependency and vulnerability scanning (scan script + npm/flutter outdated done; the 1 high severity from Mahedi's PC audit was zod 3.25.76, GHSA-mrhx-c7xc-m3w5, fixed by zod ^4.6.6 in @clinicflow/shared, lockfile 4.6.7, full check green; npm audit endpoint is still blocked on this machine so Mahedi/CI should re-run `npm audit` to confirm zero — see docs/security-review.md)
- [ ] Penetration-test fixes for critical findings (self-review done with fixes in docs/security-review.md; external pentest still required before real patient data)
- [x] Encrypted database backup schedule
- [x] Point-in-time recovery configuration where supported
- [x] Document storage backup
- [x] Restore drill with recorded RPO/RTO
- [x] Performance test against PRD targets
- [x] Cross-tenant and permission regression suite
- [x] Pilot clinic seed/demo data without real patient data
- [x] Deployment runbook and rollback plan
- [ ] Mahedi approves dev-to-main release merge (only after his real-phone test; not approved yet)

**Total: 138 checklist items. Progress is counted from this list only.**

## Current status

Phases 0–5 are on `dev` with CI green (Phase 0 c638119, Phase 1
2aeb883 + CI b817968, Phase 2 8fb70a6 CI #3, Phase 3 ed34b05 CI #4,
Phase 4 4a54bdf CI #5, Phase 5 cd3d5f3 CI #6). Phases 6–9
(consultation/prescription/diagnostics, billing/notifications/
reports/audit, premium Flutter UI, live app integration) are built
and locally proven with unit tests, real-PostgreSQL (PGlite) proofs
under the RLS app role, Flutter analyze/test, and the Phase 9
API end-to-end script.

Phase 10 hardening/backup/pilot prep is built locally: security
headers, CORS allowlist, body limits, rate limiting with credential
lockout, fail-closed production secret checks, safe errors, upload
magic-byte validation, cross-tenant/permission regression suite,
encrypted backup/restore + document-backup scripts, recorded local
restore drill, performance check vs PRD targets (login Argon2-bound
under concurrency, documented), pilot demo seed, notification
worker, deployment runbook + rollback plan.

Useful-updates rounds after Phase 10 (20 Dec 2026, local, awaiting
Mahedi's phone judgement; these deepen already-checked Phase 8/9
items, they do not add checklist items): simple-and-clean UI
redesign; patient profile timeline; reports screen; practitioners,
staff and departments/rooms management screens; explore/demo mode;
prescription/receipt share/copy; in-app notifications centre;
appointment reminder offsets + patient notification preferences;
and the zod high-severity dependency fix above. Plan: 128/138
(128 checked, 10 open).

Open items, honestly: external penetration test; `npm audit`
re-run on Mahedi's PC/CI to confirm zero after the zod fix (audit
endpoint blocked on this machine); Firebase push; real email/SMS
providers; Docker Compose integration run on a Docker machine;
generated mobile API client (OpenAPI contract is exported to
docs/openapi.json, mobile client is still hand-written);
one-command local startup verification (needs a Docker machine);
full PRD/database/UI specs in repo docs; naming/timezone/currency/
locale defaults recorded in docs (code defaults exist: Asia/Dhaka,
BDT, en, BD); real-phone end-to-end test; and Mahedi's dev-to-main
merge approval after that phone test. `main` stays untouched
until he says merge.

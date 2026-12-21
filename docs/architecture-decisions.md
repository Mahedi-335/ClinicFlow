# ClinicFlow Architecture Decisions

Status: Approved to start, 20 December 2026
Branch rule: Build in `dev` only. `main` stays untouched until Mahedi says release or merge.
Build rule: One phase, one push, one simple human commit line, wait for CI, fix CI before the next phase.

## Product direction

- ClinicFlow is a multi-tenant healthcare management platform for clinics.
- Web frontend is skipped for now by Mahedi's decision.
- The only client in this build is the Flutter Android application.
- The backend API stays, because clinic accounts, patients, appointments, live queue, prescriptions, diagnostics, billing, notifications and audit data must be shared safely between authorized users.

## Stack

| Part | Choice |
|---|---|
| Android application | Flutter + GetX |
| Backend API | NestJS + TypeScript modular monolith |
| Database | PostgreSQL + Drizzle ORM + SQL migrations |
| Tenant isolation | `organization_id` on tenant-owned records, facility scope where needed, PostgreSQL Row-Level Security, backend permission checks |
| Cache, jobs, realtime | Redis + BullMQ + WebSocket gateway |
| Documents | Private S3-compatible object storage with short-lived signed URLs |
| Auth | Email/password with Argon2id, rotating refresh tokens, TOTP MFA |
| Tests and CI | Vitest, Flutter tests, GitHub Actions |
| Deployment | Docker, managed PostgreSQL, encrypted backups |

## Repository shape

```text
ClinicFlow/
  apps/
    mobile/       Flutter Android application
  services/
    api/          NestJS API, WebSocket gateway and workers
  packages/
    shared/       Shared types, permission codes and validation schemas
  docs/
    architecture-decisions.md
    product-scope.md
    phase-plan.md
  infra/
    docker/       Local PostgreSQL, Redis and object storage
```

## Safety rules

- Tenant context comes from authenticated membership, never from a client-supplied organization id.
- Hiding a button in the app is never security; every protected API route checks permissions on the backend.
- Clinical notes and signed prescriptions are versioned or amended, never silently overwritten.
- Money uses integer minor units. Invoice totals are calculated by the server. Payments and refunds stay traceable.
- Appointment overlap and queue token uniqueness are enforced transactionally in the database.
- Audit logs are append-only. Sensitive reads and emergency break-glass access are audited.
- No autonomous diagnosis, treatment recommendation, prescription approval or unsupervised medication change.
- No real patient data in development, tests, screenshots or seed data.

## First release scope

Organization and facility setup, authentication and RBAC, patients, practitioners, appointments, queue and tokens, consultation workspace, clinical notes, prescriptions, basic diagnostics, billing and payments, notifications, operational dashboard, reports, audit logging, export and backup.

Patient self-service, telemedicine, insurance claims, advanced laboratory integrations, pharmacy inventory and enterprise analytics are later releases.

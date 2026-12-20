# ClinicFlow Database

PostgreSQL + Drizzle ORM. Schema source:
`services/api/src/db/schema.ts`. Committed migrations are readable,
hand-reviewed SQL in `services/api/src/db/migrations/`, applied in
filename order by `npm run db:migrate` and tracked in
`schema_migrations`. Seed data (system roles/permissions only, no
patient data, no secrets) lives in `services/api/src/db/seed/` and is
applied by `npm run db:seed`; it is idempotent.

## Tenant isolation, three walls

1. **Composite foreign keys.** Every tenant-owned table carries
   `organization_id` (facility-scoped tables also `facility_id`), and
   references use `(organization_id, parent_id) ->
   (organization_id, id)`. A row physically cannot reference another
   organization's patient, facility, invoice, etc.
2. **Row-Level Security.** Enabled and forced on all 37 tenant
   tables (migrations `0002` and `0003`). Policies compare `organization_id`
   with `app_current_organization_id()`, which reads the
   `app.organization_id` setting. Missing setting returns NULL and
   matches no rows: fail closed.
3. **Backend permission checks** on every protected route (Phase 3).
   Hiding a button in the app is never security.

Tenant context is set per transaction by
`services/api/src/db/tenant-context.ts`
(`set_config('app.organization_id', ..., true)`, SET LOCAL
semantics) from the authenticated membership — never from a
client-supplied organization id.

Global catalogs `users` and `permissions` have no `organization_id`:
a user may belong to many organizations, and access exists only
through `organization_memberships`. Phase 3 adds global auth tables
`user_sessions`, `auth_tokens` and `user_mfa` (migration `0003`):
authentication precedes tenant context, so lookup is by hashed token
or authenticated user id, with organization id stored and checked
for scoping/revocation. `organization_modules` is a tenant table
with RLS. See `docs/auth.md`. System roles have
`organization_id IS NULL` and are readable by every tenant; tenants
can only write their own custom roles.

## Database roles

| Role | Purpose | RLS |
|---|---|---|
| `clinicflow_migrator` | Owns schema, runs migrations and seeds | `BYPASSRLS` |
| `clinicflow_app` | API runtime connection | No bypass, not table owner |

Create them once per environment (passwords from your secret
manager, never committed):

```sql
CREATE ROLE clinicflow_migrator LOGIN BYPASSRLS PASSWORD '<secret>';
CREATE ROLE clinicflow_app LOGIN PASSWORD '<secret>';
GRANT SELECT, INSERT, UPDATE, DELETE
  ON ALL TABLES IN SCHEMA public TO clinicflow_app;
ALTER DEFAULT PRIVILEGES FOR ROLE clinicflow_migrator IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO clinicflow_app;
-- Audit/history tables stay append-only for the app role:
REVOKE UPDATE, DELETE ON audit_logs FROM clinicflow_app;
REVOKE UPDATE, DELETE ON document_access_logs FROM clinicflow_app;
REVOKE UPDATE, DELETE ON appointment_status_history FROM clinicflow_app;
```

Local Docker Compose creates one throwaway user that acts as the
migrator for development. Point `DATABASE_URL` at the migrator for
`db:migrate`/`db:seed`, and at the app role for the running API in
any shared or production environment.

## Money and clinical records

Money is integer minor units (`*_minor bigint`) plus a 3-letter
currency code; invoice totals are constrained in SQL
(`total = subtotal - discount + tax`, line total =
`quantity * unit_price`) and calculated by the server. Clinical and
financial tables carry an optimistic-lock `version`. Clinical notes
are versioned rows that supersede earlier versions; signed records
are amended, never silently overwritten. Appointment overlap per
practitioner is blocked by a GiST exclusion constraint; queue token
numbers are unique per facility, service date and queue.

## Commands

```bash
npm run infra:up        # local PostgreSQL, Redis, object storage
npm run db:migrate      # apply migrations (migrator DATABASE_URL)
npm run db:seed         # system roles/permissions (idempotent)
npm run test:integration  # cross-tenant RLS tests (needs DATABASE_URL)
```

Without `DATABASE_URL`, the integration suite skips cleanly and the
unit suite still cross-checks that every tenant table in the Drizzle
schema has RLS enabled, forced and policied in the migration SQL.

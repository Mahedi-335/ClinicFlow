# ClinicFlow Auth, Organization Setup and RBAC (Phase 3)

All routes are under `/api/v1`. Request bodies are validated with
the shared Zod schemas in `packages/shared/src/auth.ts`. Tenant
context always comes from the authenticated membership (or, during
bootstrap, from registration / the login organization slug / a
stored token) — never from a client-supplied organization id.
Tenant queries run inside a transaction that sets
`app.organization_id`, so PostgreSQL RLS scopes them (Phase 2).

## Flows

- **Register organization + owner**
  `POST /auth/register-organization` creates the organization, the
  owner user (Argon2id password hash), an active membership with the
  `organization_owner` role, default-enabled modules, and an
  optional first facility, then returns session tokens.
- **Login** `POST /auth/login` takes `organizationSlug`, `email`,
  `password` (the PRD login includes an organization identifier).
  Returns access + refresh tokens, or `{ mfaRequired: true,
  challengeToken }` when TOTP MFA is enabled.
- **Access token**: HS256 JWT, 15 minutes, claims `sub/org/mid/sid`.
  The guard re-checks the session and membership on every request,
  so logout, suspension, revocation and role changes apply
  immediately instead of at token expiry.
- **Refresh** `POST /auth/refresh`: opaque token, only its SHA-256
  hash is stored (`user_sessions`). Every refresh rotates the token
  within the same family. Reusing an already-rotated token is
  treated as theft: the whole family is revoked and
  `auth.refresh_reuse_detected` is audited. Refresh lifetime 30 days.
- **Logout** `POST /auth/logout` revokes that session (idempotent).
- **Password reset**: `POST /auth/password-reset/request` always
  returns ok (no account enumeration). A single-use hashed token
  (1 hour) is delivered through the email provider; confirming sets
  the new password and revokes all of the user's sessions.
- **Invitation**: `POST /users/invite` (`users.manage`) creates or
  reuses the user + membership (`invited`), assigns the role
  (optionally facility-scoped) and emails a single-use token
  (7 days). A supplied `facilityId` must be a facility of the
  inviting organization — a bogus or other-organization id is a
  `400` and creates no user, membership or email. `POST /auth/invitations/accept` sets the password,
  activates membership and returns session tokens.
- **Suspension / revocation**: `POST /users/:membershipId/suspend`,
  `/reactivate`, `/revoke` (`users.manage`). Suspending or revoking
  kills the member's sessions in that organization immediately.
  You cannot suspend/revoke your own membership.
- **Roles**: `GET /roles` (`roles.manage`) lists the seeded system
  roles and permissions. `PUT /users/:membershipId/roles`
  (`roles.manage`) replaces assignments; each assignment may be
  facility-scoped (`facilityId`) or organization-wide (`null`).
- **TOTP MFA**: `POST /auth/mfa/enrol` returns a secret + otpauth
  URL (secret stored AES-256-GCM encrypted), `POST /auth/mfa/confirm`
  enables it and returns 8 single-use recovery codes (only hashes
  stored), `POST /auth/mfa/verify` completes a login challenge with
  a TOTP code (±1 step tolerance) or a recovery code,
  `POST /auth/mfa/disable` requires a valid code.
- **Facility setup wizard**: `POST /facilities/wizard`
  (`facility.manage`, organization-wide) creates a facility with its
  departments and rooms in one transaction.
- **Facilities / departments / rooms**: list for any active member;
  create/update/delete need `facility.manage`. Facility-scoped
  grants only work for their own facility.
- **Modules**: `GET /modules` for any member;
  `PUT /modules/:code` (`organization.manage`) enables/disables one
  of appointments, queue, consultation, prescriptions, diagnostics,
  billing, notifications, reports.
- **Organization**: `GET /organizations/current` for any member;
  `PATCH /organizations/current` needs `organization.manage`.

## Permission guard

`AuthGuard` is deny-by-default on protected controllers: bearer
token must verify, session + membership must still be active, and
`@RequirePermission("code")` routes additionally need the permission
from the member's current role assignments. Facility-scoped
assignments grant only for that facility; routes that declare a
facility source fail closed when no facility id is present.
Sensitive separations from the shared package are preserved (for
example receptionist has no `encounters.read`, billing has no
clinical-note access, diagnostic technician cannot authorize
results).

### Facility-scoped staff on org-level routes

Some records are organization-level, with no facility partition:
the patient registry (registration/search/profile/contacts/
identifiers/clinical sub-resources/documents), the practitioner
list, the diagnostic catalog, and patient notification
preferences. Those routes accept an **optional** `facilityId`
(body on writes, query on reads/deletes):

- A supplied `facilityId` must match a grant — a receptionist
  scoped to facility A gets 403 when acting for facility B.
- With no `facilityId`, an org-wide grant works, and so does a
  facility-scoped grant when every grant carrying that permission
  is scoped to exactly one facility (implied scope). Scoped to two
  or more facilities with no `facilityId` fails closed (403,
  "facility context is required") — the client must name one.
- Patient registration audit records the supplied facility.

Honest limit: because the patient registry is shared by all
facilities in an organization, a facility-scoped receptionist can
search/read registry basics for patients also seen elsewhere in
the organization (needed for registration de-duplication). The
facility scope still limits facility-partitioned work:
appointments, queue, encounters, billing, diagnostic orders and
reports keep requiring an explicit facility id, and omitting it
there stays organization-wide-only (no implied scope, so no
cross-facility list leak). Administration stays organization-wide
only: `organization.manage`, `users.manage`, `roles.manage`,
facility create/wizard, practitioner/department/room management
(except routes already declaring a body facility), data exports
and audit export. Invite staff facility-scoped when they belong
to one branch; invite org-wide only for true all-branch staff.

## Audit events

Written to the append-only `audit_logs` in the same transaction as
the change: `organization.registered`, `organization.updated`,
`auth.login`, `auth.login_failed`, `auth.logout`, `auth.refresh`,
`auth.refresh_reuse_detected`, `auth.mfa_challenge_issued`,
`auth.mfa_verified`, `auth.mfa_recovery_code_used`,
`auth.mfa_enabled`, `auth.mfa_disabled`, `user.invited`,
`user.invitation_accepted`, `user.suspended`, `user.reactivated`,
`user.revoked`, `user.roles_changed`, `module.enabled`,
`module.disabled`, `facility.setup_wizard_completed`,
`facility.created`, `facility.updated`, `department.created`,
`room.created`.

## Storage and security decisions

- Passwords: Argon2id via `hash-wasm` (pure WebAssembly, no native
  build step in CI), OWASP parameters (19 MiB, 2 iterations, p=1).
- Migration `0003` adds `user_sessions`, `auth_tokens`, `user_mfa`
  as global auth tables (lookup by hashed token or user id, before a
  tenant context exists; organization id is stored and checked for
  scoping/revocation) and `organization_modules` as a tenant table
  with RLS. `cf_auth_organization_by_slug()` is a narrow
  SECURITY DEFINER function for pre-tenant slug resolution; it
  returns identity fields only.
- Email goes through an `EmailProvider` interface. The shipped
  console implementation logs tokens only outside production; a
  real provider plugs in without touching auth flows. In production
  it logs that a message was requested, never the token.
- Without `DATABASE_URL`, auth endpoints fail closed with 503
  (health still works). `AUTH_STORE=memory` is an explicit opt-in
  for local demos/tests only and loses data on restart.

## Environment variables

| Variable | Purpose |
|---|---|
| `DATABASE_URL` | PostgreSQL connection (app role at runtime) |
| `AUTH_JWT_SECRET` | JWT signing secret, ≥32 chars. Required in production; dev fallback outside production |
| `AUTH_ENCRYPTION_KEY` | Base64-encoded 32-byte key encrypting MFA secrets. Required in production; dev fallback outside production |
| `AUTH_STORE=memory` | Optional in-memory store for local demos/tests only |
| `NODE_ENV=production` | Enables fail-closed secret checks and token-withholding email logs |

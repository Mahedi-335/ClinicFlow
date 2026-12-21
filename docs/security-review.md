# ClinicFlow security review (Phase 10)

Date: 20 Dec 2026. Scope: self-review of the API surfaces built in
Phases 2–9. **This is not an external penetration test.** An
independent pentest is still required before real patient data is
stored (see residual risks). The phase-plan item
"Penetration-test fixes for critical findings" is therefore left
unchecked: no external pentest has happened, so claiming its fixes
would overclaim. What was done is a documented self-review with
fixes and regression tests.

## Surfaces reviewed

| Surface | Finding | Action |
|---|---|---|
| Auth tokens | Refresh rotation + reuse family revocation, hashed opaque tokens, 15-min access JWT, session/membership re-checked per request (Phases 3) | Verified; rate limiting + lockout added (below) |
| Credential endpoints | **No rate limiting/lockout** on login, MFA verify, refresh, password reset, invite accept, register, invite | Fixed: strict per-IP + per-account limits, failure lockout with doubling backoff, 429 + `Retry-After` (`src/security/rate-limit.ts`) |
| Tenant context | Org id comes from authenticated membership; client-supplied org ids are never trusted; RLS + composite FKs in PostgreSQL | Verified; cross-tenant regression suite added |
| Facility scope | Facility-scoped grants fail closed without facility context | Verified in regression suite |
| IDOR (by-id routes) | Patients/appointments/encounters/prescriptions/diagnostic orders/invoices/audit | Regression suite: org B owner gets 404/empty on every surface |
| Role separations | Receptionist/billing vs clinical, doctor vs billing/refunds, nurse vs prescription signing, technician vs result authorization | Consolidated matrix test (`test/security-regression.spec.ts`) |
| Document download | Signed 5-min token, HMAC + timing-safe compare, access log + audit | Verified |
| Document upload | **Declared MIME trusted; base64 not strictly validated** | Fixed: magic-byte sniffing (PDF/PNG/JPEG/WebP) must match declared type; strict base64 check |
| Body size | **Framework default (~100 KiB) would reject legitimate 10 MiB document uploads; no explicit limits** | Fixed: 1 MiB general / 16 MiB document route, 413 beyond |
| Headers/CORS | **No security headers, no CORS policy** | Fixed: nosniff, frame-deny, referrer, permissions policy, HSTS in production, CSP (relaxed only for Swagger), CORS allowlist env, wildcard refused in production |
| Error leakage | **Unhandled errors could return driver/SQL/stack detail** | Fixed: safe error filter, generic 500, redacted server log |
| WebSocket queue | Token + live session on connect, per-subscription permission, org+facility rooms, display payload has no patient identity | Verified (Phase 5 tests) |
| SQL injection | Parameterized queries throughout; dynamic patch columns whitelisted in code | Verified; **LIKE wildcards in patient search escaped** so `%` cannot enumerate a tenant's patients |
| Secrets in repo | Grep for key patterns (AWS/GitHub/private keys) and hard-coded credential assignments | No matches outside labelled dev fallbacks / examples; `.env` gitignored |
| Secret strength | Production required secrets, but placeholder/low-entropy values could pass length check | Fixed: boot refuses placeholder/low-entropy secrets, memory store, disabled rate limiting, wildcard CORS, non-https notification webhook (`src/security/production-config.ts`, docs/secrets.md) |
| API docs exposure | Swagger UI served in every environment | Fixed: off in production unless `ENABLE_API_DOCS=1` |
| Audit/log redaction | Tokens/passwords must never be logged; dev console email logs tokens outside production only | Redaction helper + test; production email path withholds tokens |

## Dependency scanning

`npm run scan:deps` (`scripts/scan-deps.sh`) runs `npm audit
--audit-level=high`, `npm outdated`, and `flutter pub outdated`.
On this machine the npm audit endpoint is blocked by registry
policy (`403 policy_denied`); the script exits 2 and says so
instead of pretending clean.

Update 20 Dec 2026 (dependency triage): Mahedi's PC audit reported
1 high severity. It was identified here by querying the OSV
advisory database for every package/version in `package-lock.json`
(306 packages): exactly one match — **zod 3.25.76,
GHSA-mrhx-c7xc-m3w5 / CVE-2023-54404 (HIGH)**, memory exhaustion
when validating oversized arrays; fixed only in zod 4.6.6+ (no
patched 3.x). Existing mitigations already capped every array
schema with `.max(...)` and capped request body size, but the
version was still flagged. Fix: `@clinicflow/shared` now depends
on `zod ^4.6.6` (lockfile resolves 4.6.7, the only lockfile
change) plus a one-line type fix in
`services/api/src/auth/validate.ts` (Zod 4 issue paths are
`PropertyKey[]`). No `npm audit fix --force`. `npm run check`
(format, lint, typecheck, tests, build) passes, and a re-query of
OSV over the updated lockfile returns zero vulnerabilities.
Mahedi/CI should still re-run `npm audit` where the endpoint works
to confirm zero, because that endpoint is blocked here.

Outdated check on 20 Dec 2026 after the fix (majors are deliberate
upgrades, not drive-by bumps; nothing else was bumped): NestJS
11.2.14 → 12.x available, TypeScript 5.9.3 → 7.x. Flutter
(`flutter pub outdated`): nothing upgradable within current
constraints; only majors available (cupertino_icons 2.0.0,
flutter_lints 6.0.0), deliberately not taken as a patch update.

## Residual risks (before real patient data)

1. **External penetration test** by an independent tester.
2. **npm audit** re-run on Mahedi's PC/CI to confirm zero after
   the zod 4.6.7 fix (endpoint blocked here; OSV re-scan is clean).
3. Rate limiter is **in-memory per API instance**; multi-instance
   deployments need the Redis-backed implementation behind the
   same `RateLimiter` interface, or limits multiply per instance.
4. WebSocket event bus is in-process (single instance) — same
   Redis fan-out item.
5. No virus scanning on document uploads yet; magic-byte check
   only. Add ClamAV/provider scanning before pilot if documents
   come from untrusted sources.
6. Real email/SMS/push providers not connected; console/webhook
   adapters only. Firebase push not configured.
7. Docker Compose integration tests (real PostgreSQL/MinIO) still
   not run on a Docker machine; PGlite proofs cover SQL/RLS logic.
8. Privacy/legal review for the pilot country, data-retention and
   breach-notification procedure, and clinic staff training.
9. Login is Argon2id CPU-bound (see docs/performance.md); scale
   API instances or move hashing to worker threads before a large
   concurrent-login load. Do not weaken Argon2 parameters.

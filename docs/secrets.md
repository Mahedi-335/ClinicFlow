# ClinicFlow secrets: generation, storage, rotation

Never commit a real secret. `.env` is gitignored; `.env.example`
contains only local throwaway values and placeholders. In
production the API **refuses to boot** with missing, short,
placeholder, or low-entropy secrets (`assertProductionConfig`).

## Required production secrets

| Variable | Generate with | Notes |
|---|---|---|
| `AUTH_JWT_SECRET` | `openssl rand -base64 48` | Signs 15-min access tokens. Rotating logs everyone out. |
| `AUTH_ENCRYPTION_KEY` | `openssl rand -base64 32` | AES-256-GCM for MFA secrets. Rotating without re-encrypting breaks MFA enrolments — plan a migration. |
| `DATABASE_URL` | provider console | App role (no `BYPASSRLS`) for the API; migrator role only for migrations/backups. |
| `S3_ACCESS_KEY` / `S3_SECRET_KEY` | storage provider | Private bucket only; least-privilege policy for that bucket. |
| `DOCUMENT_SIGNING_SECRET` | `openssl rand -base64 48` | Only when `DOCUMENT_STORAGE=memory` (not recommended in production). |
| `NOTIFICATION_WEBHOOK_TOKEN` | `openssl rand -base64 32` | Required when `NOTIFICATION_WEBHOOK_URL` is set; https only. |
| Backup encryption | `age-keygen` (recipient public, identity private) or a passphrase file `chmod 600` | Identity/passphrase stored **separately from backups**; losing it makes backups unreadable. |

## Storage

- Use the host's secret manager (cloud secret store, Docker
  secrets, or a root-only env file `chmod 600`). Never in git,
  chat, screenshots, or the Flutter app (the app holds only the
  user's session tokens in secure storage).
- Separate secrets per environment (dev/staging/production) and
  per clinic deployment where feasible.

## Rotation procedure

1. Generate the new value; store it in the secret manager.
2. Deploy with the new value during a quiet window.
   - `AUTH_JWT_SECRET`: all access tokens invalidate; refresh
     tokens (hashed, DB-stored) still work, so users mostly stay
     signed in after one refresh. Expect a login spike otherwise.
   - `S3_*`: create new key, deploy, verify document upload +
     signed download, then disable the old key.
   - `DATABASE_URL`: rotate the DB role password, deploy, verify
     `/api/v1/health` + a login, then revoke the old password.
   - `AUTH_ENCRYPTION_KEY`: do **not** rotate casually. Requires
     re-encrypting stored MFA secrets with a one-off script and
     verifying TOTP login before removing the old key.
   - Backup age identity: generate new keypair, switch
     `BACKUP_AGE_RECIPIENT`, keep the old identity until every
     backup encrypted to it has aged out of retention.
3. Record date, actor, and reason in the clinic's ops log (never
   the secret value).
4. If a secret may have leaked: rotate immediately, revoke
   sessions for affected users (suspend/reactivate or password
   reset), and review audit logs for the exposure window.

## Local development

Dev fallbacks exist so the API runs locally; they are labelled
`dev-only` and are refused in production. Local Docker values in
`.env.example` (`clinicflow_local_only` etc.) must never be used
on a reachable server.

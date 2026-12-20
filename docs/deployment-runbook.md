# ClinicFlow deployment runbook + rollback plan

## Options

1. **Single VPS + Docker Compose (pilot default):** API container
   (or systemd Node), PostgreSQL, Redis, MinIO, Caddy/Nginx TLS
   reverse proxy on one host; nightly encrypted backups off-host.
   Cheapest; single point of failure accepted for pilot with
   tested restore.
2. **Managed services (growth):** managed PostgreSQL with PITR,
   managed object storage, API on a small container platform,
   Redis for rate-limit/WebSocket fan-out when >1 API instance.

## Deploy checklist

1. Host: firewall (only 80/443 + SSH), automatic security
   updates, non-root service user, NTP.
2. Env from secret manager (docs/secrets.md): `NODE_ENV=production`,
   `AUTH_JWT_SECRET`, `AUTH_ENCRYPTION_KEY`, `DATABASE_URL`
   (app role), `S3_*`, optional `CORS_ALLOWED_ORIGINS`,
   `TRUST_PROXY=1` behind the reverse proxy, rate-limit overrides
   only with a recorded reason. The API refuses weak production
   config at boot.
3. Database roles: migrator (BYPASSRLS, migrations/backups only)
   and app role (RLS enforced) per docs/database.md.
4. Order: `npm ci` → `npm run build` → `npm run db:migrate`
   (migrator URL) → `npm run db:seed` → start API → verify
   `GET /api/v1/health` → seed pilot/demo only if intended
   (`npm run seed:pilot`, demo data, delete before real use).
5. TLS reverse proxy example (Caddy):

   ```caddyfile
   clinic.example.com {
       reverse_proxy 127.0.0.1:3000
   }
   ```

   The API sets HSTS in production; keep Swagger docs off
   (`ENABLE_API_DOCS` unset) on public hosts.
6. Notification worker: one per organization,
   `npm run worker:notifications` under systemd, or cron with
   `WORKER_ONCE=1` every minute. Service user needs
   `exports.manage` or `organization.manage`.
7. Backups: schedule `scripts/backup-db.sh` +
   `scripts/backup-documents.sh` (docs/backup-restore.md),
   off-host copy, failure alerting, first restore drill recorded
   before go-live.
8. Monitoring: health endpoint uptime check, disk usage, backup
   job success, API error log review. Audit log is in-app
   (`audit.read`).

## Rollback plan

- **App rollback:** keep the previous release artifact/image;
  redeploy it and restart. Migrations are forward-only: only
  roll the app back across a migration if that migration was
  additive (new tables/columns) — check the migration file first.
  Never hand-edit production schema to force a rollback.
- **Bad migration/data corruption:** stop API writes, restore
  the latest verified backup (or PITR to just before the event)
  into a scratch database, verify, then cut over
  (docs/backup-restore.md). Announce downtime to the clinic;
  paper fallback for appointments/queue during the window.
- **Compromised secret:** rotate per docs/secrets.md, revoke
  sessions, review audit logs.
- **Decision rule:** if patient-safety workflows (queue,
  consultation, prescription) are broken and no fix lands within
  the clinic's tolerance, roll back first, debug after.

## Release checklist (before real patients)

- [ ] Mahedi's real-phone end-to-end test passed; dev→main merge
      approved by Mahedi (not before).
- [ ] `npm run scan:deps` actually performed; high/critical fixed.
- [ ] External penetration test; critical findings fixed.
- [ ] Real email provider (reset/invite), SMS provider, and
      Firebase push configured and tested, or explicitly deferred
      with clinic agreement.
- [ ] Docker Compose integration run (PostgreSQL + MinIO) green.
- [ ] Backup + restore drill on the deployment host recorded.
- [ ] Performance re-measured on staging/pilot host.
- [ ] Privacy/legal review, retention policy, breach procedure,
      staff training, demo data removed.
- [ ] Support contact + incident procedure agreed with the clinic.

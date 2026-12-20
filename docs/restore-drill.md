# ClinicFlow restore drill record

Procedure: docs/backup-restore.md. Script: `npm run restore:drill`
(real `pg_dump`/`pg_restore` mode when `DRILL_DATABASE_URL` +
PostgreSQL client tools exist; otherwise a local API
export → encrypt → fresh-import drill).

## Drill 1 — 20 Dec 2026 (local, this machine)

- Mode: local API export/import — **no PostgreSQL binaries on this
  machine**, so this is not a production database restore proof.
- Seeded 25 demo patients in a memory-mode API, exported through
  the API, encrypted with openssl AES-256-CBC/PBKDF2 (same
  settings as `scripts/backup-db.sh`), killed the server, started
  a fresh empty API, decrypted, re-imported, verified count.
- Result: **PASS** — 25/25 patients restored.
- Export time: 196 ms. Restore time: 1,169 ms (**RTO ≈ 1.2 s**
  for this tiny local dataset; production RTO must be measured
  with a production-size backup).
- RPO: backup was seconds old in the drill. Production RPO is
  set by backup frequency (nightly ⇒ ≤ 24 h; hourly/WAL ⇒ ≤ 1 h).

## Still required before pilot

1. Real drill on the deployment host: `pg_dump` the staging
   database, restore into a scratch database with
   `scripts/restore-db.sh`, run migrations/seed, verify counts +
   login + document download, record timings here.
2. If using managed PostgreSQL PITR: provider restore test to a
   point in time, recorded here.
3. Repeat quarterly; append each drill below with date, backup
   age, restore duration, verifier, and result.

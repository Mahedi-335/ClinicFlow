# ClinicFlow backup, PITR, and restore

Targets for pilot: **RPO ≤ 24 h** (nightly encrypted backup) or
**≤ 1 h** with hourly backups / WAL archiving; **RTO ≤ 4 h** for a
single-clinic deployment, proven by a recorded drill
(docs/restore-drill.md), not assumed.

## Database backup

`scripts/backup-db.sh`: `pg_dump --format=custom`, encrypted with
`age` (preferred) or `openssl` (AES-256-CBC, PBKDF2), SHA-256
sidecar, `chmod 600`, retention rotation
(`BACKUP_RETENTION_DAYS`, default 30). Plaintext backups are
refused unless `BACKUP_ALLOW_PLAINTEXT=1` (local drill only).
Use the **migrator** role for `DATABASE_URL` so RLS does not hide
rows from the dump. Copy every backup **off-host** to object
storage with versioning; a backup on the same disk is not a backup.

Schedule (pick one):

```cron
# /etc/cron.d/clinicflow-backup  (nightly 02:15, hourly variant: 15 * * * *)
15 2 * * * clinicflow cd /opt/clinicflow && DATABASE_URL=... BACKUP_DIR=/var/backups/clinicflow BACKUP_ENCRYPTION=age BACKUP_AGE_RECIPIENT=age1... bash scripts/backup-db.sh >> /var/log/clinicflow-backup.log 2>&1
```

```ini
# systemd: clinicflow-backup.service + .timer (OnCalendar=daily)
[Service]
Type=oneshot
WorkingDirectory=/opt/clinicflow
EnvironmentFile=/etc/clinicflow/backup.env
ExecStart=/bin/bash scripts/backup-db.sh
```

Alert on failure: cron mail, systemd `OnFailure=`, or a dead-man's
switch ping at the end of the job. An unmonitored backup job is a
future incident.

## Point-in-time recovery (where supported)

- **Managed PostgreSQL** (recommended for pilot): enable the
  provider's automated backups + PITR, set retention ≥ 7 days,
  and record the restore procedure + a test restore in
  docs/restore-drill.md. This is configuration on the provider,
  not code in this repo.
- **Self-hosted**: WAL archiving gives PITR between base backups:
  `wal_level=replica`, `archive_mode=on`,
  `archive_command='test ! -f /var/backups/clinicflow/wal/%f && cp %p /var/backups/clinicflow/wal/%f'`,
  periodic `pg_basebackup`, and `restore_command` +
  `recovery_target_time` on the restore host. Test the full
  replay in a drill before trusting it; archive storage must be
  off-host and monitored for gaps.

## Document storage backup

`scripts/backup-documents.sh`: mirrors the private bucket to a
second bucket (ideally a second account) **without propagating
deletes**, or archives a local MinIO directory. Enable bucket
**versioning** on both buckets in the provider console; database
backup and document backup must be taken at compatible times so
document metadata never points at missing objects.

## Restore

`scripts/restore-db.sh <file>`: verifies checksum, decrypts,
`pg_restore --clean --if-exists`. It refuses non-drill database
names unless `RESTORE_CONFIRM=overwrite-live` is set for a real
disaster. After restore: `npm run db:migrate`, `npm run db:seed`
(roles/permissions), verify row counts per organization, log in
as owner, open a patient, download a document, then point the
API at the restored database. Restore documents from the mirror
bucket if the primary bucket was lost.

## Drill cadence

Quarterly, and after any backup tooling change: restore the
latest production backup into a scratch database, run the
verification steps, record date/backup age (RPO), restore
duration (RTO), and result in docs/restore-drill.md. A backup
that has never been restored is a hope, not a backup.

#!/usr/bin/env bash
# ClinicFlow encrypted PostgreSQL backup.
#
# Usage:
#   DATABASE_URL=postgres://migrator:...@host:5432/clinicflow \
#   BACKUP_DIR=/var/backups/clinicflow \
#   BACKUP_ENCRYPTION=age BACKUP_AGE_RECIPIENT=age1... \
#   bash scripts/backup-db.sh
#
# Encryption (required in production, BACKUP_ALLOW_PLAINTEXT=1 only
# for local drills):
#   BACKUP_ENCRYPTION=age     -> needs `age` + BACKUP_AGE_RECIPIENT
#   BACKUP_ENCRYPTION=openssl -> needs BACKUP_PASSPHRASE_FILE (chmod 600)
# Retention: BACKUP_RETENTION_DAYS (default 30) prunes old files in
# BACKUP_DIR matching clinicflow-*.dump*.
# Schedule examples (cron/systemd) are in docs/backup-restore.md.
set -euo pipefail

: "${DATABASE_URL:?DATABASE_URL is required (use the migrator role)}"
BACKUP_DIR="${BACKUP_DIR:-./backups}"
RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-30}"
mkdir -p "$BACKUP_DIR"
chmod 700 "$BACKUP_DIR" 2>/dev/null || true

stamp="$(date -u +%Y%m%dT%H%M%SZ)"
base="$BACKUP_DIR/clinicflow-$stamp.dump"
tmp="$(mktemp "$BACKUP_DIR/.clinicflow-$stamp.XXXXXX")"
trap 'rm -f "$tmp"' EXIT

command -v pg_dump >/dev/null || { echo "pg_dump not found; install PostgreSQL client tools" >&2; exit 1; }

# Custom format: compressed, selective restore, parallel restore.
pg_dump --format=custom --no-owner --no-privileges "$DATABASE_URL" > "$tmp"
test -s "$tmp" || { echo "backup is empty; aborting" >&2; exit 1; }

case "${BACKUP_ENCRYPTION:-}" in
  age)
    : "${BACKUP_AGE_RECIPIENT:?BACKUP_AGE_RECIPIENT is required for age encryption}"
    command -v age >/dev/null || { echo "age not found" >&2; exit 1; }
    age --recipient "$BACKUP_AGE_RECIPIENT" --output "$base.age" "$tmp"
    out="$base.age"
    ;;
  openssl)
    : "${BACKUP_PASSPHRASE_FILE:?BACKUP_PASSPHRASE_FILE is required for openssl encryption}"
    test -r "$BACKUP_PASSPHRASE_FILE" || { echo "passphrase file not readable" >&2; exit 1; }
    openssl enc -aes-256-cbc -salt -pbkdf2 -iter 200000 \
      -in "$tmp" -out "$base.enc" -pass "file:$BACKUP_PASSPHRASE_FILE"
    out="$base.enc"
    ;;
  "")
    if [ "${BACKUP_ALLOW_PLAINTEXT:-}" != "1" ]; then
      echo "refusing plaintext backup: set BACKUP_ENCRYPTION=age|openssl (or BACKUP_ALLOW_PLAINTEXT=1 for a local drill only)" >&2
      exit 1
    fi
    cp "$tmp" "$base"
    out="$base"
    ;;
  *)
    echo "unknown BACKUP_ENCRYPTION: $BACKUP_ENCRYPTION" >&2
    exit 1
    ;;
esac

chmod 600 "$out"
sha256sum "$out" > "$out.sha256" 2>/dev/null || shasum -a 256 "$out" > "$out.sha256"
echo "backup written: $out ($(stat -c%s "$out" 2>/dev/null || stat -f%z "$out") bytes)"

# Retention rotation (only our own files).
find "$BACKUP_DIR" -maxdepth 1 -name 'clinicflow-*.dump*' -type f \
  -mtime "+$RETENTION_DAYS" -print -delete || true
echo "retention: kept last $RETENTION_DAYS days in $BACKUP_DIR"
echo "reminder: copy off-host (object storage with versioning) - a backup on the same disk is not a backup"

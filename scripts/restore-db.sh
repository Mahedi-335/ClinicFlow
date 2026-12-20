#!/usr/bin/env bash
# ClinicFlow database restore from a backup-db.sh file.
#
# Usage:
#   DATABASE_URL=postgres://migrator:...@host:5432/clinicflow_restore \
#   BACKUP_AGE_IDENTITY_FILE=~/.config/age/clinicflow.txt \
#   bash scripts/restore-db.sh /var/backups/clinicflow/clinicflow-....dump.age
#
# Safety: refuses to restore into a database whose name does not
# contain "restore" or "drill" unless RESTORE_CONFIRM=overwrite-live
# is set explicitly. Always drill into a scratch database first
# (docs/backup-restore.md).
set -euo pipefail

file="${1:?usage: restore-db.sh <backup-file>}"
: "${DATABASE_URL:?DATABASE_URL is required (target database)}"
test -r "$file" || { echo "backup file not readable: $file" >&2; exit 1; }

db_name="$(printf '%s' "$DATABASE_URL" | sed -E 's#.*/([^/?]+).*#\1#')"
case "$db_name" in
  *restore*|*drill*|*test*) ;;
  *)
    if [ "${RESTORE_CONFIRM:-}" != "overwrite-live" ]; then
      echo "refusing: target database '$db_name' does not look like a restore/drill database." >&2
      echo "Set RESTORE_CONFIRM=overwrite-live only for a real disaster restore." >&2
      exit 1
    fi
    ;;
esac

if [ -r "$file.sha256" ]; then
  (cd "$(dirname "$file")" && (sha256sum -c "$(basename "$file").sha256" 2>/dev/null || shasum -a 256 -c "$(basename "$file").sha256"))
fi

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
case "$file" in
  *.age)
    : "${BACKUP_AGE_IDENTITY_FILE:?BACKUP_AGE_IDENTITY_FILE is required for .age backups}"
    age --decrypt --identity "$BACKUP_AGE_IDENTITY_FILE" --output "$tmp" "$file"
    ;;
  *.enc)
    : "${BACKUP_PASSPHRASE_FILE:?BACKUP_PASSPHRASE_FILE is required for .enc backups}"
    openssl enc -d -aes-256-cbc -pbkdf2 -iter 200000 \
      -in "$file" -out "$tmp" -pass "file:$BACKUP_PASSPHRASE_FILE"
    ;;
  *.dump)
    cp "$file" "$tmp"
    ;;
  *)
    echo "unknown backup extension: $file" >&2
    exit 1
    ;;
esac

command -v pg_restore >/dev/null || { echo "pg_restore not found" >&2; exit 1; }
# --clean --if-exists makes re-running into the same scratch DB safe.
pg_restore --clean --if-exists --no-owner --no-privileges \
  --dbname "$DATABASE_URL" "$tmp"
echo "restore complete into '$db_name'"
echo "next: run migrations (npm run db:migrate), seed roles if needed (npm run db:seed),"
echo "then verify row counts and log in before pointing the API at this database."

#!/usr/bin/env bash
# ClinicFlow patient-document storage backup.
#
# Production (S3-compatible): enable bucket VERSIONING + a lifecycle
# rule on the provider, then mirror to a second bucket/account with
# rclone or aws-cli. This script performs the mirror when the tools
# and env are present; it never deletes from the destination
# (sync without --delete) so an accidental source wipe cannot
# propagate.
#
#   S3_ENDPOINT=https://... S3_BUCKET=clinicflow-documents \
#   BACKUP_S3_BUCKET=clinicflow-documents-backup \
#   bash scripts/backup-documents.sh
#
# Local/MinIO mirror to disk:
#   DOCUMENTS_LOCAL_DIR=/data/minio/clinicflow-documents \
#   BACKUP_DIR=/var/backups/clinicflow/documents \
#   bash scripts/backup-documents.sh
set -euo pipefail

if [ -n "${DOCUMENTS_LOCAL_DIR:-}" ]; then
  : "${BACKUP_DIR:?BACKUP_DIR is required with DOCUMENTS_LOCAL_DIR}"
  mkdir -p "$BACKUP_DIR"
  stamp="$(date -u +%Y%m%dT%H%M%SZ)"
  archive="$BACKUP_DIR/documents-$stamp.tar.gz"
  tar -czf "$archive" -C "$(dirname "$DOCUMENTS_LOCAL_DIR")" "$(basename "$DOCUMENTS_LOCAL_DIR")"
  chmod 600 "$archive"
  sha256sum "$archive" > "$archive.sha256" 2>/dev/null || shasum -a 256 "$archive" > "$archive.sha256"
  echo "documents archive written: $archive"
  echo "encrypt + copy off-host like the database backup (scripts/backup-db.sh pattern)"
  exit 0
fi

: "${S3_BUCKET:?S3_BUCKET is required}"
: "${BACKUP_S3_BUCKET:?BACKUP_S3_BUCKET is required (separate bucket, ideally separate account)}"
endpoint_args=()
if [ -n "${S3_ENDPOINT:-}" ]; then
  endpoint_args=(--endpoint-url "$S3_ENDPOINT")
fi

if command -v aws >/dev/null; then
  # No --delete on purpose: backup must survive source deletion.
  aws "${endpoint_args[@]}" s3 sync "s3://$S3_BUCKET" "s3://$BACKUP_S3_BUCKET"
elif command -v rclone >/dev/null; then
  rclone copy ":s3:$S3_BUCKET" ":s3:$BACKUP_S3_BUCKET" --progress
else
  echo "install aws-cli or rclone for S3 document backup, or set DOCUMENTS_LOCAL_DIR" >&2
  exit 1
fi
echo "documents mirrored: s3://$S3_BUCKET -> s3://$BACKUP_S3_BUCKET (no deletes propagated)"
echo "verify bucket versioning is ON for both buckets in the provider console"

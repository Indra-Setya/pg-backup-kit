#!/usr/bin/env bash
# pg-backup-kit — Integrity-verified PostgreSQL & MySQL restore helper with --dry-run mode.

set -euo pipefail

DRY_RUN=0
BACKUP_FILE=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -h|--help)
      echo "Usage: db-restore.sh <backup.sql.gz[.enc]> [--dry-run]"
      exit 0
      ;;
    *)
      BACKUP_FILE="$1"
      shift
      ;;
  esac
done

if [[ -z "${BACKUP_FILE}" || ! -f "${BACKUP_FILE}" ]]; then
  echo "error: backup file not found: ${BACKUP_FILE:-<none>}" >&2
  exit 1
fi

SHA_FILE="${BACKUP_FILE}.sha256"
if [[ -f "${SHA_FILE}" ]]; then
  echo "[pg-backup-kit] Verifying SHA-256 checksum..."
  (cd "$(dirname "${BACKUP_FILE}")" && sha256sum -c "$(basename "${SHA_FILE}")")
else
  echo "[pg-backup-kit] WARNING: checksum sidecar ${SHA_FILE} not found; skipping checksum verification." >&2
fi

stream_sql() {
  if [[ "${BACKUP_FILE}" == *.enc ]]; then
    : "${BACKUP_ENCRYPTION_KEY:?BACKUP_ENCRYPTION_KEY is required to decrypt .enc backup}"
    openssl enc -d -aes-256-cbc -pbkdf2 -in "${BACKUP_FILE}" -pass env:BACKUP_ENCRYPTION_KEY | gunzip -c
  else
    gunzip -c "${BACKUP_FILE}"
  fi
}

if [[ "${DRY_RUN}" -eq 1 ]]; then
  LINE_COUNT="$(stream_sql | wc -l)"
  echo "[pg-backup-kit] DRY-RUN OK: archive decrypted/decompressed cleanly (${LINE_COUNT} SQL lines)."
  exit 0
fi

DB_ENGINE="${DB_ENGINE:-postgres}"
DB_HOST="${DB_HOST:-127.0.0.1}"
DB_PORT="${DB_PORT:-}"
DB_NAME="${DB_NAME:?DB_NAME is required}"
DB_USER="${DB_USER:?DB_USER is required}"
DB_PASSWORD="${DB_PASSWORD:-}"

case "${DB_ENGINE}" in
  postgres)
    PORT="${DB_PORT:-5432}"
    export PGPASSWORD="${DB_PASSWORD}"
    stream_sql | psql -h "${DB_HOST}" -p "${PORT}" -U "${DB_USER}" -v ON_ERROR_STOP=1 "${DB_NAME}"
    unset PGPASSWORD
    ;;
  mysql)
    PORT="${DB_PORT:-3306}"
    export MYSQL_PWD="${DB_PASSWORD}"
    stream_sql | mysql -h "${DB_HOST}" -P "${PORT}" -u "${DB_USER}" "${DB_NAME}"
    unset MYSQL_PWD
    ;;
  *)
    echo "error: unsupported DB_ENGINE='${DB_ENGINE}'" >&2
    exit 1
    ;;
esac

echo "[pg-backup-kit] Restore completed successfully into ${DB_ENGINE}/${DB_NAME}."

#!/usr/bin/env bash
# pg-backup-kit — Automated PostgreSQL & MySQL backup with gzip, optional AES-256 encryption,
# SHA-256 checksum sidecar, and GFS retention pruning.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

DB_ENGINE="${DB_ENGINE:-postgres}" # postgres | mysql
DB_HOST="${DB_HOST:-127.0.0.1}"
DB_PORT="${DB_PORT:-}"
DB_NAME="${DB_NAME:?DB_NAME is required}"
DB_USER="${DB_USER:?DB_USER is required}"
DB_PASSWORD="${DB_PASSWORD:-}"

BACKUP_DIR="${BACKUP_DIR:-${ROOT_DIR}/backups}"
BACKUP_PREFIX="${BACKUP_PREFIX:-${DB_NAME}}"
BACKUP_ENCRYPTION_KEY="${BACKUP_ENCRYPTION_KEY:-}"
KEEP_DAILY="${KEEP_DAILY:-7}"
KEEP_WEEKLY="${KEEP_WEEKLY:-4}"
KEEP_MONTHLY="${KEEP_MONTHLY:-6}"
WEBHOOK_URL="${WEBHOOK_URL:-}"

mkdir -p "${BACKUP_DIR}"
TIMESTAMP="$(date -u +%Y%m%d_%H%M%S)"
BASE_FILE="${BACKUP_DIR}/${BACKUP_PREFIX}_${TIMESTAMP}.sql.gz"

log() {
  printf '[%s] [pg-backup-kit] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

notify_webhook() {
  local status="$1"
  local details="$2"
  [[ -z "${WEBHOOK_URL}" ]] && return 0
  command -v curl >/dev/null 2>&1 || return 0
  curl -fsSL -X POST -H "Content-Type: application/json" \
    -d "{\"content\":\"[pg-backup-kit] **${status}** (${DB_ENGINE}/${DB_NAME}): ${details}\"}" \
    "${WEBHOOK_URL}" >/dev/null || true
}

log "Starting ${DB_ENGINE} backup for database '${DB_NAME}'..."

case "${DB_ENGINE}" in
  postgres)
    PORT="${DB_PORT:-5432}"
    export PGPASSWORD="${DB_PASSWORD}"
    pg_dump -h "${DB_HOST}" -p "${PORT}" -U "${DB_USER}" --no-owner --no-privileges "${DB_NAME}" \
      | gzip -9 > "${BASE_FILE}"
    unset PGPASSWORD
    ;;
  mysql)
    PORT="${DB_PORT:-3306}"
    export MYSQL_PWD="${DB_PASSWORD}"
    mysqldump -h "${DB_HOST}" -P "${PORT}" -u "${DB_USER}" --single-transaction --quick --routines "${DB_NAME}" \
      | gzip -9 > "${BASE_FILE}"
    unset MYSQL_PWD
    ;;
  *)
    log "ERROR: Unsupported DB_ENGINE='${DB_ENGINE}' (expected 'postgres' or 'mysql')"
    exit 1
    ;;
esac

FINAL_FILE="${BASE_FILE}"
if [[ -n "${BACKUP_ENCRYPTION_KEY}" ]]; then
  ENC_FILE="${BASE_FILE}.enc"
  openssl enc -aes-256-cbc -pbkdf2 -salt -in "${BASE_FILE}" -out "${ENC_FILE}" -pass env:BACKUP_ENCRYPTION_KEY
  rm -f "${BASE_FILE}"
  FINAL_FILE="${ENC_FILE}"
  log "Encrypted backup using AES-256-CBC (PBKDF2)."
fi

(cd "$(dirname "${FINAL_FILE}")" && sha256sum "$(basename "${FINAL_FILE}")" > "$(basename "${FINAL_FILE}").sha256")
SIZE_HUMAN="$(du -h "${FINAL_FILE}" | cut -f1)"
log "Backup created: ${FINAL_FILE} (${SIZE_HUMAN})"

if command -v python3 >/dev/null 2>&1 && [[ -f "${ROOT_DIR}/src/retention.py" ]]; then
  python3 "${ROOT_DIR}/src/retention.py" prune "${BACKUP_DIR}" \
    --prefix "${BACKUP_PREFIX}" \
    --keep-daily "${KEEP_DAILY}" \
    --keep-weekly "${KEEP_WEEKLY}" \
    --keep-monthly "${KEEP_MONTHLY}"
fi

notify_webhook "SUCCESS" "Saved $(basename "${FINAL_FILE}") (${SIZE_HUMAN})"
log "Backup workflow complete."

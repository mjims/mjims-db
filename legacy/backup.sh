/usr/local/bin/db_backup_all_per_db.sh
#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

# -----------------------
# LOAD ENV
# -----------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="${SCRIPT_DIR}/db_backup_env"

if [[ ! -f "${ENV_FILE}" ]]; then
  echo "Missing ${ENV_FILE}" >&2
  exit 2
fi
# shellcheck disable=SC1090
source "${ENV_FILE}"

# -----------------------
# LOGGING
# -----------------------
LOGFILE="${LOG_FILE:-/var/log/db_backup_local.log}"
exec 3>&1 1>>"${LOGFILE}" 2>&1

echo "=== START BACKUP $(date -u +'%Y-%m-%dT%H:%M:%SZ') ==="

# -----------------------
# CREATE LOCAL OUTPUT DIR
# -----------------------
TODAY=$(date +"${DATE_FORMAT}")
OUT_DIR="${LOCAL_BACKUP_ROOT%/}/${TODAY}"
mkdir -p "${OUT_DIR}"
chmod 700 "${OUT_DIR}"

echo "Local output root: ${OUT_DIR}"

# -----------------------
# LIST DATABASES
# -----------------------
DBS_TMP="/tmp/dbs_list_$$.txt"
> "${DBS_TMP}"

if [[ "${DB_TYPE}" == "mysql" ]]; then
  command -v mysqldump >/dev/null || { echo "mysqldump not found"; exit 3; }
  export MYSQL_PWD="${DB_PASSWORD}"
  mysql -h "${DB_HOST}" -P "${DB_PORT}" -u "${DB_USER}" -sN -e "SHOW DATABASES;" \
    | while read -r db; do
        skip="no"
        IFS=',' read -ra EX <<< "${EXCLUDE_DBS}"
        for x in "${EX[@]}"; do
          [[ "${db}" == "${x}" ]] && skip="yes" && break
        done
        [[ "${skip}" == "no" ]] && echo "${db}"
      done > "${DBS_TMP}"
  unset MYSQL_PWD

elif [[ "${DB_TYPE}" == "pgsql" || "${DB_TYPE}" == "postgres" ]]; then
  command -v pg_dump >/dev/null || { echo "pg_dump not found"; exit 4; }
  export PGPASSWORD="${DB_PASSWORD}"
  psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -At -c "SELECT datname FROM pg_database WHERE datistemplate = false;" \
    | while read -r db; do
        skip="no"
        IFS=',' read -ra EX <<< "${EXCLUDE_DBS}"
        for x in "${EX[@]}"; do
          [[ "${db}" == "${x}" ]] && skip="yes" && break
        done
        [[ "${skip}" == "no" ]] && echo "${db}"
      done > "${DBS_TMP}"
  unset PGPASSWORD
else
  echo "Unsupported DB_TYPE=${DB_TYPE}" >&2
  exit 5
fi

mapfile -t DBS < "${DBS_TMP}"
[[ ${#DBS[@]} -eq 0 ]] && { echo "No databases found to backup."; exit 0; }

echo "Databases to backup: ${DBS[*]}"

# -----------------------
# DUMP DATABASES
# -----------------------
for DB in "${DBS[@]}"; do
  SAFE_DBNAME=$(echo "${DB}" | tr '/' '_' | tr ' ' '_' )
  OUTFILE="${OUT_DIR}/${SAFE_DBNAME}_$(date +'%Y-%m-%d').sql.gz"
  echo "Dumping ${DB} -> ${OUTFILE} ..."
  
  if [[ "${DB_TYPE}" == "mysql" ]]; then
    export MYSQL_PWD="${DB_PASSWORD}"
    if [[ "${USE_PV}" == "yes" && -n "$(command -v pv 2>/dev/null)" ]]; then
      mysqldump --single-transaction --quick --skip-lock-tables -h "${DB_HOST}" -P "${DB_PORT}" -u "${DB_USER}" "${DB}" \
        | pv -N "mysqldump:${DB}" \
        | gzip -c > "${OUTFILE}"
    else
      mysqldump --single-transaction --quick --skip-lock-tables -h "${DB_HOST}" -P "${DB_PORT}" -u "${DB_USER}" "${DB}" \
        | gzip -c > "${OUTFILE}"
    fi
    unset MYSQL_PWD
  else
    export PGPASSWORD="${DB_PASSWORD}"
    if [[ "${USE_PV}" == "yes" && -n "$(command -v pv 2>/dev/null)" ]]; then
      pg_dump -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -F p "${DB}" \
        | pv -N "pg_dump:${DB}" \
        | gzip -c > "${OUTFILE}"
    else
      pg_dump -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -F p "${DB}" \
        | gzip -c > "${OUTFILE}"
    fi
    unset PGPASSWORD
  fi
done

echo "Backup files are in: ${OUT_DIR}"

# -----------------------
# LOCAL RETENTION
# -----------------------
if [[ -n "${RETENTION_DAYS:-}" && "${RETENTION_DAYS}" -gt 0 ]]; then
  echo "Applying local retention: deleting folders older than ${RETENTION_DAYS} days"
  find "${LOCAL_BACKUP_ROOT%/}/" -maxdepth 1 -mindepth 1 -type d -mtime +${RETENTION_DAYS} -exec rm -rf {} \; || true
fi

# -----------------------
# CLOUD UPLOAD
# -----------------------
if [[ -n "${RCLONE_REMOTE:-}" ]]; then
  if [[ -z "${RCLONE_CONFIG_PATH:-}" ]]; then
    echo "RCLONE_CONFIG_PATH not set; skipping cloud upload."
  else
    export RCLONE_CONFIG="${RCLONE_CONFIG_PATH}"
    echo "Uploading ${OUT_DIR} to ${RCLONE_REMOTE%/}/${TODAY}/ ..."
    rclone copy "${OUT_DIR}" "${RCLONE_REMOTE%/}/${TODAY}/" --progress --create-empty-src-dirs
    echo "Upload finished."

    # Remote retention
    if [[ -n "${RETENTION_DAYS:-}" && "${RETENTION_DAYS}" -gt 0 ]]; then
      echo "Applying remote retention: keeping ${RETENTION_DAYS} days"
      rclone delete --min-age "${RETENTION_DAYS}d" "${RCLONE_REMOTE%/}/" || true
      rclone cleanup "${RCLONE_REMOTE%/}/" || true
    fi
  fi
fi

echo "=== FINISH BACKUP $(date -u +'%Y-%m-%dT%H:%M:%SZ') ==="

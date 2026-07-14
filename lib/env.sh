#!/usr/bin/env bash
# M'JIMS DB Backup — system paths, configuration load/write, version.
#
# MJIMS_PREFIX (empty in production) lets install/uninstall/update target a
# sandbox directory for testing, e.g. MJIMS_PREFIX=/tmp/fakeroot ./install.sh

MJIMS_PREFIX="${MJIMS_PREFIX:-}"
MJIMS_LIB_DIR="${MJIMS_PREFIX}/usr/local/lib/mjims-db"
MJIMS_BIN_FILE="${MJIMS_PREFIX}/usr/local/bin/mjims-db"
MJIMS_ETC_DIR="${MJIMS_PREFIX}/etc/mjims-db"
MJIMS_CONFIG="${MJIMS_CONFIG:-${MJIMS_ETC_DIR}/mjims-db.conf}"
MJIMS_CRON_FILE="${MJIMS_PREFIX}/etc/cron.d/mjims-db"
MJIMS_LOG_DIR="${MJIMS_PREFIX}/var/log/mjims-db"

mjims_version() {
  cat "${MJIMS_HOME}/VERSION" 2>/dev/null || printf 'unknown\n'
}

config_exists() { [[ -f "$MJIMS_CONFIG" ]]; }

config_require() {
  config_exists || ui_die "No configuration found at ${MJIMS_CONFIG}. Run the installer first: sudo ./install.sh"
  [[ -r "$MJIMS_CONFIG" ]] || ui_die "Cannot read ${MJIMS_CONFIG} (permission denied). Try again with sudo."
}

# Source the config file and fill in safe defaults for every optional key so
# the rest of the code can run under `set -u`.
config_load() {
  # shellcheck disable=SC1090
  source "$MJIMS_CONFIG"

  DB_TYPE="${DB_TYPE:-mysql}"
  DB_HOST="${DB_HOST:-127.0.0.1}"
  if [[ -z "${DB_PORT:-}" ]]; then
    [[ "$DB_TYPE" == "mysql" ]] && DB_PORT="3306" || DB_PORT="5432"
  fi
  DB_USER="${DB_USER:-}"
  DB_PASSWORD="${DB_PASSWORD:-}"
  EXCLUDE_DBS="${EXCLUDE_DBS:-}"

  LOCAL_BACKUP_ROOT="${LOCAL_BACKUP_ROOT:-${MJIMS_PREFIX}/var/backups/mjims-db}"
  RETENTION_DAYS="${RETENTION_DAYS:-30}"
  DATE_FORMAT="${DATE_FORMAT:-%Y-%m-%d}"
  LOG_FILE="${LOG_FILE:-${MJIMS_LOG_DIR}/mjims-db.log}"
  USE_PV="${USE_PV:-yes}"

  CLOUD_DRIVER="${CLOUD_DRIVER:-rclone}"
  RCLONE_REMOTE="${RCLONE_REMOTE:-}"
  RCLONE_CONFIG_PATH="${RCLONE_CONFIG_PATH:-}"

  NOTIFY_ENABLED="${NOTIFY_ENABLED:-no}"
  SMTP_HOST="${SMTP_HOST:-}"
  SMTP_PORT="${SMTP_PORT:-587}"
  SMTP_TLS="${SMTP_TLS:-yes}"
  SMTP_USER="${SMTP_USER:-}"
  SMTP_PASSWORD="${SMTP_PASSWORD:-}"
  SMTP_FROM="${SMTP_FROM:-}"
  SMTP_TO="${SMTP_TO:-}"

  CRON_ENABLED="${CRON_ENABLED:-no}"
  CRON_FREQUENCY="${CRON_FREQUENCY:-daily}"
  CRON_TIME="${CRON_TIME:-02:00}"
  CRON_DAY="${CRON_DAY:-0}"
}

# Render templates/env.template with the current values of the configuration
# variables and write it to MJIMS_CONFIG with 600 permissions.
config_write() {
  local template="${MJIMS_HOME}/templates/env.template" out key
  [[ -f "$template" ]] || ui_die "Missing template: ${template}"
  out="$(<"$template")"
  for key in DB_TYPE DB_HOST DB_PORT DB_USER DB_PASSWORD EXCLUDE_DBS \
             LOCAL_BACKUP_ROOT RETENTION_DAYS LOG_FILE USE_PV \
             CLOUD_DRIVER RCLONE_REMOTE RCLONE_CONFIG_PATH \
             NOTIFY_ENABLED SMTP_HOST SMTP_PORT SMTP_TLS SMTP_USER \
             SMTP_PASSWORD SMTP_FROM SMTP_TO \
             CRON_ENABLED CRON_FREQUENCY CRON_TIME CRON_DAY; do
    out="${out//__${key}__/${!key:-}}"
  done
  mkdir -p "$(dirname "$MJIMS_CONFIG")"
  (umask 077; printf '%s\n' "$out" > "$MJIMS_CONFIG")
  chmod 600 "$MJIMS_CONFIG"
}

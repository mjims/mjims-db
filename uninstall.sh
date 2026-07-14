#!/usr/bin/env bash
#
# M'JIMS DB Backup — uninstaller.
# Usage: sudo ./uninstall.sh   (or: mjims-db uninstall)
#
set -euo pipefail
IFS=$'\n\t'

MJIMS_HOME="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")" && pwd)"
export MJIMS_HOME

for _lib in "$MJIMS_HOME"/lib/*.sh "$MJIMS_HOME"/lib/cloud/*.sh; do
  # shellcheck disable=SC1090
  source "$_lib"
done
unset _lib
ui_init

if [[ -z "$MJIMS_PREFIX" && "$(id -u)" -ne 0 ]]; then
  ui_die "Root privileges required. Please run: sudo mjims-db uninstall"
fi

ui_section "Uninstall M'JIMS DB Backup"
ask_yesno "This will remove M'JIMS DB Backup from this system. Continue?" "n" \
  || { printf 'Uninstall cancelled.\n'; exit 0; }

# Load the config first (if any) so we know where backups and logs live.
BACKUP_ROOT=""
LOG_PATH=""
if config_exists; then
  config_load
  BACKUP_ROOT="$LOCAL_BACKUP_ROOT"
  LOG_PATH="$LOG_FILE"
fi

printf '\nRemoving scheduled backup...\n'
cron_remove
ui_ok "Cron removed"

printf '\nRemoving program files...\n'
rm -f "$MJIMS_BIN_FILE"
rm -rf "$MJIMS_LIB_DIR"
ui_ok "$MJIMS_BIN_FILE"
ui_ok "$MJIMS_LIB_DIR"

printf '\n'
if config_exists; then
  if ask_yesno "Remove the configuration (${MJIMS_CONFIG})?" "n"; then
    rm -rf "$MJIMS_ETC_DIR"
    ui_ok "Configuration removed"
  else
    ui_info "Configuration kept at ${MJIMS_CONFIG}"
  fi
fi

if [[ -n "$LOG_PATH" && -f "$LOG_PATH" ]]; then
  if ask_yesno "Remove the logs (${LOG_PATH})?" "n"; then
    rm -f "$LOG_PATH"
    rmdir "$MJIMS_LOG_DIR" 2>/dev/null || true
    ui_ok "Logs removed"
  else
    ui_info "Logs kept at ${LOG_PATH}"
  fi
fi

if [[ -n "$BACKUP_ROOT" && -d "$BACKUP_ROOT" ]]; then
  if ask_yesno "Remove ALL local backups (${BACKUP_ROOT})? This cannot be undone." "n"; then
    rm -rf "$BACKUP_ROOT"
    ui_ok "Backups removed"
  else
    ui_info "Backups kept at ${BACKUP_ROOT}"
  fi
fi

printf '\n%s\n' "M'JIMS DB Backup has been uninstalled."

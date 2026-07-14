#!/usr/bin/env bash
# M'JIMS DB Backup — timestamped file logging.
# log_init picks the log file (config LOG_FILE, else default), falling back to
# a user-writable location when running unprivileged.

log_init() {
  MJIMS_ACTIVE_LOG="${LOG_FILE:-${MJIMS_LOG_DIR}/mjims-db.log}"
  local dir
  dir="$(dirname "$MJIMS_ACTIVE_LOG")"
  if ! mkdir -p "$dir" 2>/dev/null || ! touch "$MJIMS_ACTIVE_LOG" 2>/dev/null; then
    MJIMS_ACTIVE_LOG="${HOME}/.mjims-db.log"
    touch "$MJIMS_ACTIVE_LOG" 2>/dev/null || MJIMS_ACTIVE_LOG="/dev/null"
  fi
}

_log() {
  printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2" \
    >> "${MJIMS_ACTIVE_LOG:-/dev/null}"
}

log_info()  { _log "INFO"  "$1"; }
log_warn()  { _log "WARN"  "$1"; }
log_error() { _log "ERROR" "$1"; }

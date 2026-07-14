#!/usr/bin/env bash
# M'JIMS DB Backup — retention policy (local dated folders + cloud remote).

retention_local() {
  [[ -n "${RETENTION_DAYS:-}" ]] && (( RETENTION_DAYS > 0 )) || return 0
  [[ -d "${LOCAL_BACKUP_ROOT:-}" ]] || return 0
  log_info "Local retention: removing folders older than ${RETENTION_DAYS} days"
  find "${LOCAL_BACKUP_ROOT%/}/" -maxdepth 1 -mindepth 1 -type d \
    -mtime +"$RETENTION_DAYS" -exec rm -rf {} + 2>/dev/null || true
}

retention_remote() {
  cloud_enabled || return 0
  [[ -n "${RETENTION_DAYS:-}" ]] && (( RETENTION_DAYS > 0 )) || return 0
  log_info "Cloud retention: removing files older than ${RETENTION_DAYS} days"
  cloud_call retention "$RETENTION_DAYS"
}

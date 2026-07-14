#!/usr/bin/env bash
# M'JIMS DB Backup — backup orchestration.
# Flow: connect → list databases → dump each one → verify → retention →
# cloud upload → email report.

# --- DB_TYPE dispatch --------------------------------------------------------

db_driver() { # echoes the driver prefix for the configured DB_TYPE
  case "${DB_TYPE:-mysql}" in
    mysql)          printf 'mysql\n' ;;
    pgsql|postgres) printf 'pg\n' ;;
    *)              ui_die "Unsupported DB_TYPE: ${DB_TYPE}" ;;
  esac
}

db_client_ok()       { "$(db_driver)_client_ok"; }
db_test_connection() { "$(db_driver)_test_connection"; }
db_list_databases()  { "$(db_driver)_list_databases"; }
db_dump_db()         { "$(db_driver)_dump_db" "$@"; }
db_restore_db()      { "$(db_driver)_restore_db" "$@"; }

db_client_hint() {
  case "$(db_driver)" in
    mysql) printf 'Install it with: apt install mysql-client (or mariadb-client)\n' ;;
    pg)    printf 'Install it with: apt install postgresql-client\n' ;;
  esac
}

# Reads database names on stdin and drops the ones listed in EXCLUDE_DBS.
db_filter_excluded() {
  local -a excluded=()
  IFS=',' read -ra excluded <<< "${EXCLUDE_DBS:-}"
  local db x keep
  while IFS= read -r db; do
    keep="yes"
    for x in "${excluded[@]}"; do
      [[ "$db" == "$x" ]] && { keep="no"; break; }
    done
    [[ "$keep" == "yes" ]] && printf '%s\n' "$db"
  done
  return 0
}

# --- helpers -----------------------------------------------------------------

backup_verify() { # $1=dump file → 0 if non-empty and a valid gzip archive
  [[ -s "$1" ]] && gzip -t "$1" 2>/dev/null
}

backup_human_size() { # $1=bytes
  if command -v numfmt >/dev/null 2>&1; then
    numfmt --to=iec --suffix=B "$1"
  else
    printf '%s bytes\n' "$1"
  fi
}

backup_latest_dir() { # echoes the most recent dated backup folder, if any
  [[ -d "${LOCAL_BACKUP_ROOT:-}" ]] || return 0
  find "${LOCAL_BACKUP_ROOT%/}/" -maxdepth 1 -mindepth 1 -type d -printf '%f\n' 2>/dev/null \
    | sort -r | head -n 1
}

# --- main entry point --------------------------------------------------------

backup_run() {
  local only_db=""
  while (( $# )); do
    case "$1" in
      --db)
        [[ -n "${2:-}" ]] || ui_die "--db requires a database name"
        only_db="$2"; shift 2 ;;
      *) ui_die "Unknown option for backup: $1 (usage: mjims-db backup [--db <name>])" ;;
    esac
  done

  config_require
  config_load
  log_init
  SECONDS=0

  local today out_dir
  today="$(date +"${DATE_FORMAT}")"
  out_dir="${LOCAL_BACKUP_ROOT%/}/${today}"

  ui_section "M'JIMS DB Backup — $(date '+%Y-%m-%d %H:%M:%S')"
  log_info "=== Backup started (${DB_TYPE} @ ${DB_HOST}:${DB_PORT}) ==="

  if ! db_client_ok; then
    log_error "Database client not found for ${DB_TYPE}"
    ui_die "Database client for ${DB_TYPE} not found. $(db_client_hint)"
  fi

  printf '  Testing connection to %s:%s ...\n' "$DB_HOST" "$DB_PORT"
  if ! db_test_connection; then
    log_error "Connection to ${DB_HOST}:${DB_PORT} failed"
    mail_send_report "FAILED" "$(mail_report_row "(connection to ${DB_HOST}:${DB_PORT})" "-" "FAILED")" \
      0 "0B" "${SECONDS}s" "skipped" || true
    ui_die "Cannot connect to the database server. Check your configuration: mjims-db config"
  fi
  ui_ok "Connection successful"

  mkdir -p "$out_dir"
  chmod 700 "$out_dir"

  # Build the list of databases to dump
  local -a dbs=()
  if [[ -n "$only_db" ]]; then
    dbs=("$only_db")
  else
    mapfile -t dbs < <(db_list_databases | db_filter_excluded)
  fi
  if (( ${#dbs[@]} == 0 )); then
    log_warn "No databases found to backup"
    ui_warn "No databases found to backup."
    return 0
  fi
  local dbs_pretty
  dbs_pretty="$(IFS=' '; printf '%s' "${dbs[*]}")"
  printf '  Databases to backup: %s\n\n' "$dbs_pretty"
  log_info "Databases to backup: ${dbs_pretty}"

  # Dump each database
  local db safe outfile size_h rows_html="" failures=0 ok_count=0 total_bytes=0
  for db in "${dbs[@]}"; do
    safe="$(printf '%s' "$db" | tr '/ ' '__')"
    outfile="${out_dir}/${safe}_${today}.sql.gz"
    if db_dump_db "$db" "$outfile" && backup_verify "$outfile"; then
      total_bytes=$(( total_bytes + $(stat -c %s "$outfile") ))
      size_h="$(backup_human_size "$(stat -c %s "$outfile")")"
      ui_ok "${db}  (${size_h})"
      log_info "Dumped ${db} -> ${outfile} (${size_h})"
      rows_html+="$(mail_report_row "$db" "$size_h" "OK")"
      ok_count=$(( ok_count + 1 ))
    else
      rm -f "$outfile"
      ui_fail "${db}  (dump failed)"
      log_error "Dump failed for ${db}"
      rows_html+="$(mail_report_row "$db" "-" "FAILED")"
      failures=$(( failures + 1 ))
    fi
  done

  # Retention + cloud
  local cloud_status="disabled"
  retention_local
  if cloud_enabled; then
    local cloud_label
    cloud_label="$(cloud_describe)"
    printf '\n  Uploading to %s ...\n' "$cloud_label"
    if cloud_upload "$out_dir" "$today"; then
      ui_ok "Upload finished"
      log_info "Uploaded ${out_dir} to ${cloud_label} [${today}]"
      cloud_status="uploaded to ${cloud_label}"
      retention_remote
    else
      ui_fail "Cloud upload failed"
      log_error "Cloud upload to ${cloud_label} failed"
      cloud_status="FAILED"
      failures=$(( failures + 1 ))
    fi
  fi

  # Report
  local status="OK" total_h duration
  (( failures > 0 )) && status="FAILED"
  total_h="$(backup_human_size "$total_bytes")"
  duration="$(( SECONDS / 60 ))m $(( SECONDS % 60 ))s"

  if mail_enabled; then
    printf '\n  Sending email report...\n'
    if mail_send_report "$status" "$rows_html" "$ok_count" "$total_h" "$duration" "$cloud_status"; then
      ui_ok "Email sent to ${SMTP_TO}"
    else
      ui_warn "Email report could not be sent (see logs)"
    fi
  fi

  printf '\n'
  ui_line
  ui_kv "Status"     "$status"
  ui_kv "Databases"  "${ok_count}/${#dbs[@]} backed up"
  ui_kv "Total size" "$total_h"
  ui_kv "Duration"   "$duration"
  ui_kv "Local"      "$out_dir"
  ui_kv "Cloud"      "$cloud_status"
  ui_line
  log_info "=== Backup finished: ${status} (${ok_count}/${#dbs[@]} ok, ${total_h}, ${duration}) ==="

  (( failures == 0 ))
}

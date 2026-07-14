#!/usr/bin/env bash
# M'JIMS DB Backup — interactive database restore from a local backup.
# Flow: pick a date → pick a dump → pick the target database → double
# confirmation (the target name must be retyped) → restore.

restore_run() {
  config_require
  config_load
  log_init

  local root="${LOCAL_BACKUP_ROOT%/}"

  ui_section "Restore a database"

  db_client_ok || ui_die "Database client for ${DB_TYPE} not found. $(db_client_hint)"

  # 1. Pick a backup date (local first, otherwise transparently from the cloud)
  local -a dates=()
  local from_cloud="no"
  if [[ -d "$root" ]]; then
    mapfile -t dates < <(find "$root/" -maxdepth 1 -mindepth 1 -type d -printf '%f\n' 2>/dev/null | sort -r)
  fi
  if (( ${#dates[@]} == 0 )); then
    if cloud_enabled && cloud_engine_ready; then
      printf '  No local backups in %s — checking %s ...\n' "$root" "$(cloud_describe)"
      mapfile -t dates < <(cloud_list_dates)
      from_cloud="yes"
    fi
    if (( ${#dates[@]} == 0 )); then
      ui_fail "No backups found (locally in ${root}$(cloud_enabled && printf ' or in the cloud'))."
      exit 1
    fi
    ui_section "Available backups"
  fi
  local choice date_name date_dir
  choice="$(ask_choice "Backup date" "${dates[@]}")"
  date_name="${dates[$((choice - 1))]}"
  date_dir="${root}/${date_name}"

  if [[ "$from_cloud" == "yes" ]]; then
    printf '\n  Downloading backup %s from %s ...\n' "$date_name" "$(cloud_describe)"
    mkdir -p "$date_dir"
    if ! cloud_download "$date_name" "$date_dir"; then
      rm -rf "$date_dir"
      ui_die "Download failed. Check the logs: mjims-db logs"
    fi
    ui_ok "Backup downloaded to ${date_dir}"
    log_info "Downloaded cloud backup ${date_name} to ${date_dir}"
  fi

  # 2. Pick a dump file
  local -a dumps=()
  mapfile -t dumps < <(find "$date_dir/" -maxdepth 1 -name '*.sql.gz' -printf '%f\n' 2>/dev/null | sort)
  (( ${#dumps[@]} > 0 )) || ui_die "No .sql.gz dumps found in ${date_dir}."
  choice="$(ask_choice "Dump file" "${dumps[@]}")"
  local dump_file="${date_dir}/${dumps[$((choice - 1))]}"

  backup_verify "$dump_file" || ui_die "Dump file is corrupted (gzip test failed): ${dump_file}"

  # 3. Target database (default: name encoded in the file name)
  local suggested target
  suggested="$(basename "$dump_file")"
  suggested="${suggested%.sql.gz}"
  suggested="${suggested%_[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]}"
  target="$(ask_input "Restore into database" "$suggested")"
  [[ -n "$target" ]] || ui_die "No target database given."

  # 4. Double confirmation — restoring overwrites data
  printf '\n'
  ui_warn "This will ${C_BOLD}OVERWRITE${C_RESET} the database '${target}' on ${DB_HOST}:${DB_PORT}"
  ui_warn "with the contents of $(basename "$dump_file")."
  printf '\n'
  local typed
  typed="$(ask_input "Type the database name to confirm")"
  if [[ "$typed" != "$target" ]]; then
    ui_fail "Confirmation did not match. Nothing was restored."
    exit 1
  fi

  printf '\n  Testing connection...\n'
  db_test_connection || ui_die "Cannot connect to the database server."
  ui_ok "Connection successful"

  printf '  Restoring %s into %s ...\n' "$(basename "$dump_file")" "$target"
  log_info "Restore started: ${dump_file} -> ${target}"
  if db_restore_db "$target" "$dump_file"; then
    ui_ok "Restore completed successfully."
    log_info "Restore finished: ${target}"
  else
    log_error "Restore failed: ${dump_file} -> ${target}"
    ui_die "Restore failed. Check the logs: mjims-db logs"
  fi
}

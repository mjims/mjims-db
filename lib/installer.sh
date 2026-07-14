#!/usr/bin/env bash
# M'JIMS DB Backup — interactive installation wizard, called by install.sh.

installer_main() {
  log_init
  ui_banner
  installer_welcome
  installer_checks
  installer_configure_db
  installer_configure_storage
  installer_configure_cloud
  installer_configure_mail
  installer_configure_cron
  installer_summary
  installer_apply
  installer_finish
}

installer_welcome() {
  cat <<EOF

This installer will configure everything for you.

${C_BOLD}Features${C_RESET}
--------
 ${C_GREEN}✓${C_RESET} Automatic MySQL / MariaDB backups
 ${C_GREEN}✓${C_RESET} Automatic PostgreSQL backups
 ${C_GREEN}✓${C_RESET} Local backups with retention policy
 ${C_GREEN}✓${C_RESET} Google Drive / OneDrive / Dropbox / S3 / NAS support
 ${C_GREEN}✓${C_RESET} Email notifications (SMTP)
 ${C_GREEN}✓${C_RESET} Automatic cron configuration
 ${C_GREEN}✓${C_RESET} Backup verification
 ${C_GREEN}✓${C_RESET} Restore ready

${C_BOLD}Requirements${C_RESET}
------------
 • Linux server
 • Root privileges
 • Internet connection (optional, for cloud)

EOF
  ask_enter
}

installer_checks() {
  ui_step "1/5" "Checking operating system..."
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    ui_ok "$(. /etc/os-release && printf '%s' "${PRETTY_NAME:-Linux}") detected"
  else
    ui_warn "Unknown Linux distribution (continuing anyway)"
  fi

  ui_step "2/5" "Checking privileges..."
  if [[ -n "$MJIMS_PREFIX" ]]; then
    ui_warn "MJIMS_PREFIX=${MJIMS_PREFIX} — sandbox install, root not required"
  elif [[ "$(id -u)" -eq 0 ]]; then
    ui_ok "Running as root"
  else
    ui_fail "Root privileges required"
    ui_die "Please run: sudo ./install.sh"
  fi

  ui_step "3/5" "Checking dependencies..."
  local dep missing=0
  for dep in bash gzip find curl tar; do
    if command -v "$dep" >/dev/null 2>&1; then
      ui_ok "$dep"
    else
      ui_fail "$dep (missing)"
      missing=1
    fi
  done
  (( missing == 0 )) || ui_die "Install the missing dependencies first (apt install gzip findutils curl tar)."

  ui_step "4/5" "Checking database clients..."
  local found=0
  if mysql_client_ok; then ui_ok "mysqldump (MySQL / MariaDB)"; found=1; else ui_warn "mysqldump not found"; fi
  if pg_client_ok; then ui_ok "pg_dump (PostgreSQL)"; found=1; else ui_warn "pg_dump not found"; fi
  if (( found == 0 )); then
    ui_die "No database client found. Install mysql-client, mariadb-client or postgresql-client and run the installer again."
  fi

  ui_step "5/5" "Checking internet connection..."
  if curl -fsI --connect-timeout 8 https://rclone.org >/dev/null 2>&1; then
    ui_ok "Internet reachable"
  else
    ui_warn "No internet access (cloud features will be unavailable)"
  fi

  if config_exists; then
    printf '\n'
    ui_warn "An existing installation was detected (${MJIMS_CONFIG})."
    ask_yesno "Reconfigure and overwrite the current settings?" "n" \
      || { printf 'Installation cancelled.\n'; exit 0; }
  fi
}

installer_configure_db() {
  ui_section "Database Configuration"

  local choice
  choice="$(ask_choice "Database type" "MySQL / MariaDB" "PostgreSQL")"
  if [[ "$choice" == "1" ]]; then
    DB_TYPE="mysql"
    EXCLUDE_DBS="information_schema,mysql,performance_schema,sys"
    mysql_client_ok || ui_die "mysql/mysqldump not found. Install it with: apt install mysql-client (or mariadb-client)"
  else
    DB_TYPE="pgsql"
    EXCLUDE_DBS=""
    pg_client_ok || ui_die "psql/pg_dump not found. Install it with: apt install postgresql-client"
  fi

  local default_port="3306"
  [[ "$DB_TYPE" == "pgsql" ]] && default_port="5432"

  while true; do
    DB_HOST="$(ask_input "Database host" "127.0.0.1")"
    DB_PORT="$(ask_validated is_port "Database port" "$default_port" "Invalid port (1-65535).")"
    DB_USER="$(ask_input_required "Database user")"
    DB_PASSWORD="$(ask_secret "Database password")"

    printf '\nTesting connection...\n\n'
    if db_test_connection; then
      ui_ok "Connection successful"
      break
    fi
    ui_fail "Connection failed"
    printf '\n'
    ask_yesno "Try again with different credentials?" "y" \
      || ui_die "Installation cancelled — could not connect to the database."
    printf '\n'
  done
}

installer_configure_storage() {
  ui_section "Backup Storage"
  LOCAL_BACKUP_ROOT="$(ask_validated is_abs_path "Where do you want local backups?" \
    "${MJIMS_PREFIX}/var/backups/mjims-db" "Please give an absolute path (starting with /).")"
  RETENTION_DAYS="$(ask_validated is_number "Keep backups for how many days? (0 = forever)" "30" "Please give a number.")"
}

installer_configure_cloud() {
  ui_section "Cloud Configuration"
  CLOUD_DRIVER="rclone"
  RCLONE_REMOTE=""
  RCLONE_CONFIG_PATH=""

  ask_yesno "Enable cloud backup (Google Drive / OneDrive / Dropbox / S3 / NAS ...)?" "n" || return 0

  printf '\nChecking cloud engine...\n\n'
  if cloud_engine_ready; then
    ui_ok "Cloud engine ready"
  elif ! cloud_engine_ensure; then
    ui_warn "Skipping cloud configuration — enable it later with: mjims-db cloud add"
    return 0
  fi

  # Reuse an already configured provider or add a new one.
  local -a remotes=() labels=()
  local remote="" r choice
  mapfile -t remotes < <(cloud_call remotes)
  if (( ${#remotes[@]} > 0 )); then
    for r in "${remotes[@]}"; do
      labels+=("$(cloud_provider_label "$(cloud_call remote_type "$r")") (${r})")
    done
    labels+=("Add a new provider...")
    ui_section "Available cloud providers"
    choice="$(ask_choice "Choice" "${labels[@]}")"
    if (( choice <= ${#remotes[@]} )); then
      remote="${remotes[$((choice - 1))]}"
    fi
  fi
  if [[ -z "$remote" ]]; then
    if cloud_call add; then
      remote="$CLOUD_NEW_REMOTE"
      ui_ok "Cloud provider '${remote}' configured"
    else
      ui_warn "Could not configure a cloud provider — cloud upload stays disabled."
      ui_info "You can retry later with: mjims-db cloud add"
      return 0
    fi
  fi

  local path
  path="$(ask_input "Remote folder" "backups/mjims-db")"
  RCLONE_REMOTE="${remote}:${path}"
  RCLONE_CONFIG_PATH="$(cloud_call config_file)"
  ui_ok "Cloud backup: $(cloud_describe)"
}

installer_configure_mail() {
  ui_section "Notifications"
  NOTIFY_ENABLED="no"
  SMTP_HOST="" SMTP_PORT="587" SMTP_TLS="yes"
  SMTP_USER="" SMTP_PASSWORD="" SMTP_FROM="" SMTP_TO=""

  ask_yesno "Enable email notifications?" "n" || return 0

  NOTIFY_ENABLED="yes"
  SMTP_HOST="$(ask_input_required "SMTP server")"
  SMTP_PORT="$(ask_validated is_port "SMTP port" "587" "Invalid port.")"
  SMTP_USER="$(ask_input "SMTP username")"
  SMTP_PASSWORD="$(ask_secret "SMTP password")"
  SMTP_FROM="$(ask_validated is_email "From address" "${SMTP_USER}" "Invalid email address.")"
  SMTP_TO="$(ask_validated is_email "To address" "" "Invalid email address.")"
}

installer_configure_cron() {
  ui_section "Automatic Backup"
  CRON_ENABLED="no"
  CRON_FREQUENCY="daily" CRON_TIME="02:00" CRON_DAY="0"

  ask_yesno "Enable automatic backups?" "y" || return 0

  CRON_ENABLED="yes"
  local choice
  choice="$(ask_choice "Frequency" "Daily" "Weekly" "Monthly")"
  case "$choice" in
    1) CRON_FREQUENCY="daily" ;;
    2) CRON_FREQUENCY="weekly" ;;
    3) CRON_FREQUENCY="monthly" ;;
  esac
  CRON_TIME="$(ask_validated is_time_hhmm "Time (24h, HH:MM)" "02:00" "Invalid time, expected HH:MM.")"
  if [[ "$CRON_FREQUENCY" == "weekly" ]]; then
    choice="$(ask_choice "Day of week" Sunday Monday Tuesday Wednesday Thursday Friday Saturday)"
    CRON_DAY="$((choice - 1))"
  fi
}

installer_summary() {
  LOG_FILE="${MJIMS_LOG_DIR}/mjims-db.log"
  USE_PV="yes"

  ui_section "Configuration Summary"
  ui_kv "Database" "$DB_TYPE"
  ui_kv "Host"     "${DB_HOST}:${DB_PORT}"
  ui_kv "User"     "$DB_USER"
  ui_kv "Local"    "$LOCAL_BACKUP_ROOT"
  if (( RETENTION_DAYS > 0 )); then
    ui_kv "Retention" "${RETENTION_DAYS} days"
  else
    ui_kv "Retention" "keep forever"
  fi
  ui_kv "Cloud" "${RCLONE_REMOTE:-disabled}"
  if [[ "$NOTIFY_ENABLED" == "yes" ]]; then
    ui_kv "Notifications" "enabled -> ${SMTP_TO}"
  else
    ui_kv "Notifications" "disabled"
  fi
  if [[ "$CRON_ENABLED" == "yes" ]]; then
    ui_kv "Cron" "$(cron_describe)"
  else
    ui_kv "Cron" "disabled"
  fi
  printf '\n'
  ask_yesno "Continue?" "y" || { printf 'Installation cancelled. Nothing was written.\n'; exit 0; }
}

# Copy the program files into MJIMS_LIB_DIR and link the binary.
# Shared with update.sh.
installer_install_files() {
  mkdir -p "$MJIMS_LIB_DIR"
  rm -rf "${MJIMS_LIB_DIR:?}/lib" "${MJIMS_LIB_DIR:?}/templates" "${MJIMS_LIB_DIR:?}/docs"
  cp -r "$MJIMS_HOME/lib" "$MJIMS_HOME/templates" "$MJIMS_LIB_DIR/"
  [[ -d "$MJIMS_HOME/docs" ]] && cp -r "$MJIMS_HOME/docs" "$MJIMS_LIB_DIR/"
  local f
  for f in mjims-db uninstall.sh update.sh VERSION logo.txt README.md LICENSE; do
    [[ -f "$MJIMS_HOME/$f" ]] && cp "$MJIMS_HOME/$f" "$MJIMS_LIB_DIR/"
  done
  chmod 755 "$MJIMS_LIB_DIR/mjims-db" "$MJIMS_LIB_DIR/uninstall.sh" "$MJIMS_LIB_DIR/update.sh"
  mkdir -p "$(dirname "$MJIMS_BIN_FILE")"
  ln -sf "$MJIMS_LIB_DIR/mjims-db" "$MJIMS_BIN_FILE"
  return 0
}

installer_apply() {
  ui_section "Installing"

  printf 'Writing configuration...\n'
  config_write
  ui_ok "$MJIMS_CONFIG"

  printf '\nInstalling files...\n'
  installer_install_files
  ui_ok "$MJIMS_LIB_DIR"
  ui_ok "$MJIMS_BIN_FILE"

  printf '\nCreating directories...\n'
  mkdir -p "$LOCAL_BACKUP_ROOT" "$MJIMS_LOG_DIR"
  chmod 700 "$LOCAL_BACKUP_ROOT"
  ui_ok "$LOCAL_BACKUP_ROOT"
  ui_ok "$MJIMS_LOG_DIR"

  if [[ "$CRON_ENABLED" == "yes" ]]; then
    printf '\nInstalling cron...\n'
    cron_install
    ui_ok "$(cron_describe)"
  fi

  printf '\nRunning first backup (this may take a while)...\n'
  if backup_run; then
    ui_ok "First backup completed"
  else
    ui_warn "First backup reported errors — check: mjims-db logs"
  fi

  if [[ "$NOTIFY_ENABLED" == "yes" ]]; then
    printf '\nSending test email...\n'
    if mail_send_test; then
      ui_ok "Test email sent to ${SMTP_TO}"
    else
      ui_warn "Test email failed — check your SMTP settings with: mjims-db config edit"
    fi
  fi
}

installer_finish() {
  printf '\n'
  ui_line
  printf '\n%s\n' "${C_GREEN}${C_BOLD}Installation completed successfully.${C_RESET}"
  cat <<EOF

${C_BOLD}Useful commands${C_RESET}
---------------
  Run backup now        mjims-db backup
  Restore               mjims-db restore
  Status                mjims-db status
  View logs             mjims-db logs
  Edit configuration    mjims-db config edit
  Manage schedule       mjims-db cron
  Version               mjims-db version
  Help                  mjims-db help

EOF
  ui_line
}

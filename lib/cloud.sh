#!/usr/bin/env bash
# M'JIMS DB Backup — cloud layer (driver-agnostic).
# The heavy lifting is delegated to a driver in lib/cloud/ selected by
# CLOUD_DRIVER (only "rclone" today). User-facing wording never mentions the
# underlying engine: the user configures "cloud providers" in M'JIMS.

cloud_enabled() { [[ -n "${RCLONE_REMOTE:-}" ]]; }

cloud_call() { # $1=driver function suffix, rest=args
  local fn="${CLOUD_DRIVER:-rclone}_driver_$1"
  shift
  "$fn" "$@"
}

cloud_engine_ready() { cloud_call installed; }

# Make sure the cloud engine is present, offering to install it.
# Returns non-zero if the engine is not available afterwards.
cloud_engine_ensure() {
  if cloud_engine_ready; then
    return 0
  fi
  ui_warn "The cloud engine is not installed yet."
  if [[ -z "$MJIMS_PREFIX" && "$(id -u)" -ne 0 ]]; then
    ui_info "Root privileges are required to install it — run this command with sudo."
    return 1
  fi
  ask_yesno "Install it now?" "y" || return 1
  printf '  Installing cloud engine (this can take a minute)...\n'
  if cloud_call install && cloud_engine_ready; then
    ui_ok "Cloud engine installed"
    return 0
  fi
  ui_fail "Cloud engine installation failed"
  ui_info "Install it manually with your package manager (e.g. apt install rclone), then retry."
  return 1
}

# Friendly label for a provider type ("drive" → "Google Drive").
cloud_provider_label() {
  case "$1" in
    drive)    printf 'Google Drive\n' ;;
    onedrive) printf 'OneDrive\n' ;;
    dropbox)  printf 'Dropbox\n' ;;
    mega)     printf 'Mega\n' ;;
    s3)       printf 'Amazon S3\n' ;;
    ftp)      printf 'FTP\n' ;;
    sftp)     printf 'SFTP\n' ;;
    smb)      printf 'NAS (SMB)\n' ;;
    webdav)   printf 'WebDAV\n' ;;
    local)    printf 'Local disk\n' ;;
    '')       printf 'Unknown\n' ;;
    *)        printf '%s\n' "$1" ;;
  esac
}

# Friendly description of the active backup target, e.g.
# "Google Drive (backups/mjims-db)".
cloud_describe() {
  cloud_enabled || { printf 'disabled\n'; return 0; }
  local name="${RCLONE_REMOTE%%:*}" path="${RCLONE_REMOTE#*:}" label
  label="$(cloud_provider_label "$(cloud_call remote_type "$name")")"
  printf '%s (%s)\n' "$label" "${path:-/}"
}

cloud_upload()     { cloud_call upload "$@"; }
cloud_download()   { cloud_call download "$@"; }
cloud_list_dates() { cloud_call list_dates; }

# --- `mjims-db cloud` subcommands ---------------------------------------------

cloud_cmd_list() {
  cloud_engine_ready || { ui_warn "No cloud provider configured. Add one with: mjims-db cloud add"; return 0; }
  local -a remotes=()
  mapfile -t remotes < <(cloud_call remotes)
  if (( ${#remotes[@]} == 0 )); then
    ui_warn "No cloud provider configured. Add one with: mjims-db cloud add"
    return 0
  fi
  ui_section "Configured cloud providers"
  local r label active=""
  cloud_enabled && active="${RCLONE_REMOTE%%:*}"
  for r in "${remotes[@]}"; do
    label="$(cloud_provider_label "$(cloud_call remote_type "$r")")"
    if [[ "$r" == "$active" ]]; then
      ui_ok "${label} (${r}) — used for backups"
    else
      ui_ok "${label} (${r})"
    fi
  done
  printf '\n'
}

cloud_cmd_add() {
  cloud_engine_ensure || ui_die "Cloud features are unavailable without the cloud engine."
  if ! cloud_call add; then
    ui_die "Could not configure the cloud provider. Check the logs: mjims-db logs"
  fi
  ui_ok "Cloud provider '${CLOUD_NEW_REMOTE}' configured"

  printf '\n'
  if ask_yesno "Use '${CLOUD_NEW_REMOTE}' as the backup upload target?" "y"; then
    local path
    path="$(ask_input "Remote folder" "backups/mjims-db")"
    RCLONE_REMOTE="${CLOUD_NEW_REMOTE}:${path}"
    RCLONE_CONFIG_PATH="${RCLONE_CONFIG_PATH:-$(cloud_call config_file)}"
    config_write
    ui_ok "Backups will be uploaded to $(cloud_describe)"
  fi
}

cloud_cmd_remove() {
  cloud_engine_ready || { ui_warn "No cloud provider configured."; return 0; }
  local -a remotes=() labels=()
  mapfile -t remotes < <(cloud_call remotes)
  (( ${#remotes[@]} > 0 )) || { ui_warn "No cloud provider configured."; return 0; }
  local r choice name
  for r in "${remotes[@]}"; do
    labels+=("$(cloud_provider_label "$(cloud_call remote_type "$r")") (${r})")
  done
  ui_section "Choose provider to remove"
  choice="$(ask_choice "Choice" "${labels[@]}")"
  name="${remotes[$((choice - 1))]}"
  ask_yesno "Remove the provider '${name}'?" "n" || { printf 'Cancelled.\n'; return 0; }
  cloud_call remove "$name"
  ui_ok "Provider '${name}' removed"
  if cloud_enabled && [[ "${RCLONE_REMOTE%%:*}" == "$name" ]]; then
    RCLONE_REMOTE=""
    config_write
    ui_warn "It was the backup upload target — cloud backup is now disabled."
    ui_info "Configure a new one with: mjims-db cloud add"
  fi
}

cloud_cmd_test() {
  cloud_engine_ready || { ui_warn "No cloud provider configured."; return 1; }
  local -a remotes=()
  mapfile -t remotes < <(cloud_call remotes)
  (( ${#remotes[@]} > 0 )) || { ui_warn "No cloud provider configured."; return 1; }

  local name
  if cloud_enabled; then
    name="${RCLONE_REMOTE%%:*}"
  elif (( ${#remotes[@]} == 1 )); then
    name="${remotes[0]}"
  else
    local choice
    choice="$(ask_choice "Provider to test" "${remotes[@]}")"
    name="${remotes[$((choice - 1))]}"
  fi

  printf '\nTesting %s...\n\n' "$(cloud_provider_label "$(cloud_call remote_type "$name")")"
  if ! cloud_call test "$name"; then
    ui_fail "Connection failed"
    return 1
  fi
}

cloud_cmd() { # entry point for `mjims-db cloud`
  config_require
  config_load
  log_init
  case "${1:-list}" in
    list)   cloud_cmd_list ;;
    add)    cloud_cmd_add ;;
    remove) cloud_cmd_remove ;;
    test)   cloud_cmd_test ;;
    *) ui_die "Unknown cloud action: $1 (usage: mjims-db cloud [add|list|remove|test])" ;;
  esac
}

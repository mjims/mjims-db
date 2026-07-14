#!/usr/bin/env bash
#
# M'JIMS DB Backup — update from a fresh copy of the repository.
# Re-installs the program files and keeps the existing configuration.
# Usage: sudo ./update.sh   (run from the new version's directory)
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
  ui_die "Root privileges required. Please run: sudo ./update.sh"
fi
if [[ "$MJIMS_HOME" == "$MJIMS_LIB_DIR" ]]; then
  ui_die "Run update.sh from a fresh copy of the repository, not from the installed directory. Or simply run: sudo mjims-db update"
fi

ui_section "Updating M'JIMS DB Backup"

installed_version="unknown"
[[ -f "$MJIMS_LIB_DIR/VERSION" ]] && installed_version="$(cat "$MJIMS_LIB_DIR/VERSION")"
new_version="$(mjims_version)"
ui_kv "Installed" "$installed_version"
ui_kv "New"       "$new_version"

printf '\nInstalling files...\n'
installer_install_files
ui_ok "$MJIMS_LIB_DIR"

# Refresh the cron entry in case its format changed between versions.
if config_exists; then
  config_load
  if [[ "$CRON_ENABLED" == "yes" ]] || cron_installed; then
    cron_install
    ui_ok "Cron refreshed: $(cron_describe)"
  fi
else
  ui_warn "No configuration found — run: sudo ./install.sh"
fi

printf '\n%s\n' "${C_GREEN}Update completed. Now running v${new_version}.${C_RESET}"

# Clean the temporary clone created by `mjims-db update`, if any.
[[ -n "${MJIMS_UPDATE_TMP:-}" ]] && rm -rf "$MJIMS_UPDATE_TMP"
exit 0

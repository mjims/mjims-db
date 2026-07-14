#!/usr/bin/env bash
# M'JIMS DB Backup — self update.
# `mjims-db update` clones the latest version and hands over to its update.sh,
# which re-installs the program files while keeping the configuration.

MJIMS_REPO_URL="${MJIMS_REPO_URL:-https://github.com/mjims/mjims-db.git}"

updater_run() {
  if [[ -z "$MJIMS_PREFIX" && "$(id -u)" -ne 0 ]]; then
    ui_die "Root privileges required. Please run: sudo mjims-db update"
  fi
  command -v git >/dev/null 2>&1 \
    || ui_die "git is required to update. Install it (apt install git), or download the latest release manually and run: sudo ./update.sh"

  ui_section "Update M'JIMS DB Backup"
  printf '  Current version: %s\n' "$(mjims_version)"
  printf '  Downloading the latest version from %s ...\n\n' "$MJIMS_REPO_URL"

  local tmp
  tmp="$(mktemp -d)"
  if ! git clone --quiet --depth 1 "$MJIMS_REPO_URL" "$tmp/mjims-db"; then
    rm -rf "$tmp"
    ui_die "Could not download the update. Check your internet connection or clone the repository manually and run: sudo ./update.sh"
  fi

  MJIMS_UPDATE_TMP="$tmp" exec bash "$tmp/mjims-db/update.sh"
}

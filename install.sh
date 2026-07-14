#!/usr/bin/env bash
#
# M'JIMS DB Backup — interactive installer.
# Usage: sudo ./install.sh
# Sandbox test install: MJIMS_PREFIX=/tmp/fakeroot ./install.sh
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

installer_main

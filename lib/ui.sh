#!/usr/bin/env bash
# M'JIMS DB Backup — terminal UI helpers (colors, banner, prompts, sections).
# Sourced by mjims-db, install.sh, uninstall.sh and update.sh. Do not execute directly.

ui_init() {
  if [[ -t 1 && -z "${NO_COLOR:-}" ]]; then
    C_RESET=$'\033[0m'
    C_BOLD=$'\033[1m'
    C_DIM=$'\033[2m'
    C_RED=$'\033[31m'
    C_GREEN=$'\033[32m'
    C_YELLOW=$'\033[33m'
    C_CYAN=$'\033[36m'
  else
    C_RESET='' C_BOLD='' C_DIM='' C_RED='' C_GREEN='' C_YELLOW='' C_CYAN=''
  fi
}

ui_line() {
  printf '%s\n' "${C_CYAN}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${C_RESET}"
}

ui_banner() {
  printf '\n'
  ui_line
  printf '\n'
  if [[ -f "${MJIMS_HOME}/logo.txt" ]]; then
    printf '%s' "$C_CYAN"
    cat "${MJIMS_HOME}/logo.txt"
    printf '%s' "$C_RESET"
  fi
  printf '\n             %s\n\n' "${C_BOLD}DB BACKUP TOOL${C_RESET}"
  ui_line
  printf 'Version : %s\n' "$(mjims_version)"
  printf 'Author  : Edouard DENLA\n'
  printf "Project : M'JIMS\n"
  printf '\nAutomatic Database Backup Solution\n'
  ui_line
}

ui_section() {
  printf '\n%s\n' "${C_BOLD}$1${C_RESET}"
  printf '%s\n' "${C_DIM}────────────────────────────────────${C_RESET}"
}

ui_step() { printf '\n%s %s\n' "${C_BOLD}[$1]${C_RESET}" "$2"; }
ui_ok()   { printf '  %s %s\n' "${C_GREEN}✓${C_RESET}" "$1"; }
ui_fail() { printf '  %s %s\n' "${C_RED}✗${C_RESET}" "$1"; }
ui_warn() { printf '  %s %s\n' "${C_YELLOW}!${C_RESET}" "$1"; }
ui_info() { printf '  %s\n' "$1"; }
ui_kv()   { printf '  %-16s %s\n' "$1" "$2"; }

ui_die() {
  printf '%s %s\n' "${C_RED}✗${C_RESET}" "$*" >&2
  exit 1
}

# Prompts print to stderr (read -p does this natively) so callers can capture
# the answer with $(ask_input ...).

ask_input() { # $1=prompt $2=default (optional) → echoes the answer
  local prompt="$1" def="${2:-}" ans
  [[ -n "$def" ]] && prompt="$prompt [$def]"
  read -rp "$prompt: " ans
  printf '%s\n' "${ans:-$def}"
}

ask_input_required() { # $1=prompt → loops until non-empty
  local ans=""
  while [[ -z "$ans" ]]; do
    ans="$(ask_input "$1")"
    [[ -z "$ans" ]] && printf '  This field is required.\n' >&2
  done
  printf '%s\n' "$ans"
}

ask_secret() { # $1=prompt → echoes the answer (input hidden)
  local ans
  read -rsp "$1: " ans
  printf '\n' >&2
  printf '%s\n' "$ans"
}

ask_yesno() { # $1=prompt $2=default (y|n) → exit status 0 = yes
  local def="${2:-n}" hint ans
  if [[ "$def" == "y" ]]; then hint="Y/n"; else hint="y/N"; fi
  read -rp "$1 ($hint): " ans
  ans="${ans:-$def}"
  [[ "${ans,,}" == "y" || "${ans,,}" == "yes" || "${ans,,}" == "o" || "${ans,,}" == "oui" ]]
}

ask_choice() { # $1=prompt $2..=options → echoes the 1-based index chosen
  local prompt="$1" i=1 opt ans
  shift
  printf '\n' >&2
  for opt in "$@"; do
    printf '  %d) %s\n' "$i" "$opt" >&2
    i=$((i + 1))
  done
  printf '\n' >&2
  while true; do
    read -rp "$prompt: " ans
    if [[ "$ans" =~ ^[0-9]+$ ]] && (( ans >= 1 && ans <= $# )); then
      printf '%s\n' "$ans"
      return 0
    fi
    printf '  Invalid choice.\n' >&2
  done
}

ask_enter() {
  read -rp "Press ENTER to continue... " _ || true
}

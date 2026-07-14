#!/usr/bin/env bash
# M'JIMS DB Backup — input validation helpers. All return 0 when valid.

is_number()    { [[ "$1" =~ ^[0-9]+$ ]]; }
is_port()      { is_number "$1" && (( $1 >= 1 && $1 <= 65535 )); }
is_time_hhmm() { [[ "$1" =~ ^([01][0-9]|2[0-3]):[0-5][0-9]$ ]]; }
is_email()     { [[ "$1" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]]; }
is_hostname()  { [[ "$1" =~ ^[A-Za-z0-9._-]+$ ]]; }
is_abs_path()  { [[ "$1" == /* ]]; }
is_weekday()   { is_number "$1" && (( $1 <= 6 )); }

# Prompt in a loop until the validator accepts the value.
# $1=validator function  $2=prompt  $3=default (optional)  $4=error message
ask_validated() {
  local validator="$1" prompt="$2" def="${3:-}" err="${4:-Invalid value.}" ans
  while true; do
    ans="$(ask_input "$prompt" "$def")"
    if "$validator" "$ans"; then
      printf '%s\n' "$ans"
      return 0
    fi
    printf '  %s\n' "$err" >&2
  done
}

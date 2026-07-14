#!/usr/bin/env bash
# M'JIMS DB Backup — scheduled backups through /etc/cron.d.

cron_installed() { [[ -f "$MJIMS_CRON_FILE" ]]; }

# Cron expression from CRON_FREQUENCY / CRON_TIME / CRON_DAY.
cron_expr() {
  local time="${CRON_TIME:-02:00}" h m
  h="${time%%:*}"
  m="${time##*:}"
  case "${CRON_FREQUENCY:-daily}" in
    daily)   printf '%s %s * * *\n' "$m" "$h" ;;
    weekly)  printf '%s %s * * %s\n' "$m" "$h" "${CRON_DAY:-0}" ;;
    monthly) printf '%s %s 1 * *\n' "$m" "$h" ;;
    *) ui_die "Unsupported CRON_FREQUENCY: ${CRON_FREQUENCY}" ;;
  esac
}

# Human description of the schedule, for summaries and status.
cron_describe() {
  local -a days=(Sunday Monday Tuesday Wednesday Thursday Friday Saturday)
  case "${CRON_FREQUENCY:-daily}" in
    daily)   printf 'Every day at %s\n' "${CRON_TIME:-02:00}" ;;
    weekly)  printf 'Every %s at %s\n' "${days[${CRON_DAY:-0}]}" "${CRON_TIME:-02:00}" ;;
    monthly) printf 'On the 1st of each month at %s\n' "${CRON_TIME:-02:00}" ;;
  esac
}

cron_install() {
  local template="${MJIMS_HOME}/templates/cron.template" out
  [[ -f "$template" ]] || ui_die "Missing template: ${template}"
  out="$(<"$template")"
  out="${out//__SCHEDULE__/$(cron_expr)}"
  out="${out//__BIN__/${MJIMS_BIN_FILE}}"
  out="${out//__LOG__/${LOG_FILE:-${MJIMS_LOG_DIR}/mjims-db.log}}"
  mkdir -p "$(dirname "$MJIMS_CRON_FILE")"
  printf '%s\n' "$out" > "$MJIMS_CRON_FILE"
  chmod 644 "$MJIMS_CRON_FILE"
  log_info "Cron installed: $(cron_describe)"
}

cron_remove() {
  rm -f "$MJIMS_CRON_FILE"
  log_info "Cron removed"
}

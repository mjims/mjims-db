#!/usr/bin/env bash
# M'JIMS DB Backup — email notifications over SMTP (via curl, not `mail`).
# Works with Gmail, OVH, Zoho, Outlook, Proton bridge, or any SMTP server.

mail_enabled() { [[ "${NOTIFY_ENABLED:-no}" == "yes" ]]; }

# Low-level sender. $1=subject $2=html body → 0 on success
mail_send() {
  local subject="$1" body="$2" tmp
  [[ -n "${SMTP_HOST:-}" && -n "${SMTP_FROM:-}" && -n "${SMTP_TO:-}" ]] || {
    log_error "SMTP settings incomplete; email not sent"
    return 1
  }
  tmp="$(mktemp)"
  {
    printf 'From: %s\n' "$SMTP_FROM"
    printf 'To: %s\n' "$SMTP_TO"
    printf 'Subject: %s\n' "$subject"
    printf 'MIME-Version: 1.0\n'
    printf 'Content-Type: text/html; charset=UTF-8\n'
    printf '\n'
    printf '%s\n' "$body"
  } > "$tmp"

  local -a args=(-sS --connect-timeout 15
                 --mail-from "$SMTP_FROM" --mail-rcpt "$SMTP_TO"
                 --upload-file "$tmp")
  if [[ "${SMTP_PORT:-587}" == "465" ]]; then
    args+=(--url "smtps://${SMTP_HOST}:${SMTP_PORT}")
  else
    args+=(--url "smtp://${SMTP_HOST}:${SMTP_PORT}")
    [[ "${SMTP_TLS:-yes}" == "yes" ]] && args+=(--ssl-reqd)
  fi
  [[ -n "${SMTP_USER:-}" ]] && args+=(--user "${SMTP_USER}:${SMTP_PASSWORD}")

  if curl "${args[@]}" >/dev/null 2>>"${MJIMS_ACTIVE_LOG:-/dev/null}"; then
    rm -f "$tmp"
    log_info "Email sent to ${SMTP_TO}: ${subject}"
    return 0
  fi
  rm -f "$tmp"
  log_error "Email to ${SMTP_TO} failed (SMTP ${SMTP_HOST}:${SMTP_PORT})"
  return 1
}

# One <tr> of the report table. $1=database $2=size $3=OK|FAILED
mail_report_row() {
  local color="#16a34a"
  [[ "$3" != "OK" ]] && color="#dc2626"
  printf '<tr><td style="padding:8px;border:1px solid #e2e8f0">%s</td><td style="padding:8px;border:1px solid #e2e8f0">%s</td><td style="padding:8px;border:1px solid #e2e8f0;color:%s;font-weight:bold">%s</td></tr>\n' \
    "$1" "$2" "$color" "$3"
}

# Render templates/mail.template and send the backup report.
# $1=status (OK|FAILED) $2=rows html $3=db count $4=total size $5=duration $6=cloud status
mail_send_report() {
  mail_enabled || return 0
  local status="$1" rows="$2" count="$3" total="$4" duration="$5" cloud="$6"
  local template="${MJIMS_HOME}/templates/mail.template" body host
  [[ -f "$template" ]] || { log_error "Missing template: ${template}"; return 1; }
  host="$(hostname -f 2>/dev/null || hostname)"

  body="$(<"$template")"
  body="${body//__STATUS__/${status}}"
  if [[ "$status" == "OK" ]]; then
    body="${body//__STATUS_COLOR__/#16a34a}"
  else
    body="${body//__STATUS_COLOR__/#dc2626}"
  fi
  body="${body//__HOSTNAME__/${host}}"
  body="${body//__DATE__/$(date '+%Y-%m-%d %H:%M:%S')}"
  body="${body//__ROWS__/${rows}}"
  body="${body//__DB_COUNT__/${count}}"
  body="${body//__TOTAL_SIZE__/${total}}"
  body="${body//__DURATION__/${duration}}"
  body="${body//__CLOUD__/${cloud}}"
  body="${body//__DB_TYPE__/${DB_TYPE:-unknown}}"
  body="${body//__VERSION__/$(mjims_version)}"

  mail_send "[mjims-db] Backup ${status} — ${host} — $(date '+%Y-%m-%d')" "$body"
}

# Simple installation test email.
mail_send_test() {
  local host
  host="$(hostname -f 2>/dev/null || hostname)"
  mail_send "[mjims-db] Test email — ${host}" \
    "<p>This is a test email from <strong>M'JIMS DB Backup</strong> on <strong>${host}</strong>.</p><p>If you are reading this, your SMTP notification settings work.</p>"
}

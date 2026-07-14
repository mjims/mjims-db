#!/usr/bin/env bash
# M'JIMS DB Backup — rclone cloud driver.
# Implements the driver API used by lib/cloud.sh. rclone is an internal
# dependency: nothing rclone-specific must ever leak into user-facing text —
# the user only sees "cloud engine" and provider names.

# --- engine ------------------------------------------------------------------

rclone_driver_installed() { command -v rclone >/dev/null 2>&1; }

rclone_driver_install() {
  local log="${MJIMS_ACTIVE_LOG:-/dev/null}"
  # Prefer the distro package manager (no extra dependencies), fall back to
  # the official install script (which requires unzip).
  if command -v apt-get >/dev/null 2>&1; then
    { DEBIAN_FRONTEND=noninteractive apt-get install -y -qq rclone \
        || { apt-get update -qq \
             && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq rclone; }
    } >>"$log" 2>&1 && return 0
  elif command -v dnf >/dev/null 2>&1; then
    dnf install -y rclone >>"$log" 2>&1 && return 0
  elif command -v yum >/dev/null 2>&1; then
    yum install -y rclone >>"$log" 2>&1 && return 0
  elif command -v pacman >/dev/null 2>&1; then
    pacman -S --noconfirm rclone >>"$log" 2>&1 && return 0
  elif command -v zypper >/dev/null 2>&1; then
    zypper --non-interactive install rclone >>"$log" 2>&1 && return 0
  elif command -v apk >/dev/null 2>&1; then
    apk add --no-cache rclone >>"$log" 2>&1 && return 0
  fi
  if ! command -v unzip >/dev/null 2>&1; then
    log_error "Cloud engine install failed: package manager unavailable and 'unzip' is missing for the fallback installer"
    return 1
  fi
  curl -fsSL https://rclone.org/install.sh | bash >>"$log" 2>&1
}

rclone_driver_config_file() {
  rclone config file 2>/dev/null | tail -n 1 || true
}

# All engine calls go through this wrapper so RCLONE_CONFIG_PATH is honored.
cloud_rclone() {
  if [[ -n "${RCLONE_CONFIG_PATH:-}" ]]; then
    rclone --config "$RCLONE_CONFIG_PATH" "$@"
  else
    rclone "$@"
  fi
}

# --- providers (remotes) -----------------------------------------------------

rclone_driver_remotes() {
  cloud_rclone listremotes 2>/dev/null | sed 's/:$//' || true
}

rclone_driver_remote_type() { # $1=remote name → its provider type
  cloud_rclone config show "$1" 2>/dev/null \
    | awk -F ' *= *' '$1 == "type" { print $2; exit }' || true
}

rclone_driver_remove() { # $1=remote name
  cloud_rclone config delete "$1" >/dev/null 2>&1
}

# Interactive provider creation. Echoes nothing; sets CLOUD_NEW_REMOTE on
# success (the name of the remote that was created), returns non-zero on
# failure or cancellation.
rclone_driver_add() {
  CLOUD_NEW_REMOTE=""
  local choice
  choice="$(ask_choice "Cloud provider" \
    "Google Drive" "OneDrive" "Dropbox" "Mega" \
    "Amazon S3 (or compatible)" "FTP" "SFTP" "NAS (SMB)" "WebDAV / Nextcloud")"

  local type="" default_name="" label=""
  case "$choice" in
    1) type="drive";   default_name="gdrive";   label="Google Drive" ;;
    2) type="onedrive" default_name="onedrive"; label="OneDrive" ;;
    3) type="dropbox"; default_name="dropbox";  label="Dropbox" ;;
    4) type="mega";    default_name="mega";     label="Mega" ;;
    5) type="s3";      default_name="s3";       label="Amazon S3" ;;
    6) type="ftp";     default_name="ftp";      label="FTP" ;;
    7) type="sftp";    default_name="sftp";     label="SFTP" ;;
    8) type="smb";     default_name="nas";      label="NAS (SMB)" ;;
    9) type="webdav";  default_name="webdav";   label="WebDAV" ;;
  esac

  # Pick a name that is not already taken
  local name existing
  existing="$(rclone_driver_remotes)"
  while true; do
    name="$(ask_input "Name for this provider" "$default_name")"
    if [[ ! "$name" =~ ^[A-Za-z0-9_-]+$ ]]; then
      printf '  Only letters, digits, - and _ are allowed.\n' >&2
      continue
    fi
    if grep -qx "$name" <<< "$existing"; then
      printf '  A provider named "%s" already exists.\n' "$name" >&2
      continue
    fi
    break
  done

  local -a params=() oauth_params=()
  local host user pass port url key secret region endpoint vendor_choice vendor
  local method ssh_user ssh_host token
  case "$type" in
    drive|onedrive|dropbox)
      printf '\nCreating %s configuration...\n' "$label"
      printf '  %s asks you to sign in and authorize access from a web browser.\n' "$label"
      if ask_yesno "Can this machine open a web browser?" "y"; then
        printf '\n  A browser window may open. If it does not, open the\n'
        printf '  http://127.0.0.1:53682/... link shown below.\n\n'
      else
        method="$(ask_choice "How do you want to authorize?" \
          "From your computer via an SSH tunnel (recommended)" \
          "From your computer by pasting a code")"
        if [[ "$method" == "1" ]]; then
          ssh_user="${SUDO_USER:-${USER:-root}}"
          ssh_host="$(hostname -I 2>/dev/null | awk '{print $1}')"
          printf '\n  Open a NEW terminal on your computer and run:\n\n'
          printf '      ssh -L 53682:127.0.0.1:53682 %s@%s\n\n' "$ssh_user" "${ssh_host:-<this-server>}"
          printf '  Keep that terminal open until the authorization is done.\n\n'
          ask_enter
          printf '\n  Now open the http://127.0.0.1:53682/... link shown below\n'
          printf '  in the browser of YOUR computer.\n\n'
        else
          # The one place where the engine cannot stay hidden: the user must
          # install rclone on their own machine to generate the code.
          printf '\n  On YOUR computer, install the cloud engine (rclone, from\n'
          printf '  https://rclone.org/downloads/), then run:\n\n'
          printf '      rclone authorize "%s"\n\n' "$type"
          printf '  Sign in and authorize in the browser that opens, then copy the\n'
          printf '  code it prints (between the ---> markers) and paste it here.\n\n'
          token="$(ask_input_required "Paste the code here")"
          oauth_params=(config_is_local false config_token "$token")
        fi
      fi
      ;;
    mega)
      user="$(ask_input_required "Mega email")"
      pass="$(ask_secret "Mega password")"
      params=(user "$user" pass "$pass")
      ;;
    s3)
      key="$(ask_input_required "Access key ID")"
      secret="$(ask_secret "Secret access key")"
      region="$(ask_input "Region" "us-east-1")"
      endpoint="$(ask_input "Custom endpoint (empty for AWS)")"
      if [[ -n "$endpoint" ]]; then
        params=(provider Other access_key_id "$key" secret_access_key "$secret" region "$region" endpoint "$endpoint")
      else
        params=(provider AWS access_key_id "$key" secret_access_key "$secret" region "$region")
      fi
      ;;
    ftp|sftp)
      host="$(ask_input_required "Server host")"
      [[ "$type" == "ftp" ]] && port="$(ask_validated is_port "Port" "21" "Invalid port.")" \
                             || port="$(ask_validated is_port "Port" "22" "Invalid port.")"
      user="$(ask_input_required "Username")"
      pass="$(ask_secret "Password")"
      params=(host "$host" port "$port" user "$user" pass "$pass")
      ;;
    smb)
      host="$(ask_input_required "NAS host or IP")"
      user="$(ask_input_required "Username")"
      pass="$(ask_secret "Password")"
      params=(host "$host" user "$user" pass "$pass")
      printf '  Note: on a NAS, start the remote folder with the share name (e.g. share/backups).\n' >&2
      ;;
    webdav)
      url="$(ask_input_required "WebDAV URL (e.g. https://cloud.example.com/remote.php/dav/files/USER)")"
      vendor_choice="$(ask_choice "Server type" "Nextcloud" "ownCloud" "Other")"
      case "$vendor_choice" in
        1) vendor="nextcloud" ;;
        2) vendor="owncloud" ;;
        *) vendor="other" ;;
      esac
      user="$(ask_input_required "Username")"
      pass="$(ask_secret "Password")"
      params=(url "$url" vendor "$vendor" user "$user" pass "$pass")
      ;;
  esac

  printf '\n  Configuring %s...\n' "$label"
  if (( ${#params[@]} > 0 )); then
    cloud_rclone config create "$name" "$type" "${params[@]}" --obscure --non-interactive \
      >/dev/null 2>>"${MJIMS_ACTIVE_LOG:-/dev/null}" || {
      log_error "Cloud provider creation failed (${label})"
      return 1
    }
  elif (( ${#oauth_params[@]} == 0 )); then
    # OAuth via browser (directly or through an SSH tunnel): the engine
    # prints the authorization link on stderr and waits for the callback.
    # That output MUST stay visible — only the final config dump (which
    # contains the access token) is silenced.
    printf '  Waiting for authorization...\n\n'
    if ! cloud_rclone config create "$name" "$type" >/dev/null; then
      log_error "Cloud provider creation failed (${label})"
      return 1
    fi
    printf '\n'
  else
    # OAuth with a pasted code: nothing interactive remains. The engine
    # silently drops an invalid code (exit 0, remote saved without token),
    # so verify the token really landed in the configuration.
    cloud_rclone config create "$name" "$type" "${oauth_params[@]}" \
      >/dev/null 2>>"${MJIMS_ACTIVE_LOG:-/dev/null}" || true
    if ! cloud_rclone config show "$name" 2>/dev/null | grep -q '^token *= *.'; then
      cloud_rclone config delete "$name" >/dev/null 2>&1 || true
      log_error "Cloud provider creation failed (${label}): pasted code rejected"
      printf '  The code was not accepted — nothing was configured.\n' >&2
      return 1
    fi
  fi
  log_info "Cloud provider added: ${name} (${label})"
  CLOUD_NEW_REMOTE="$name"
  return 0
}

# --- connectivity ------------------------------------------------------------

rclone_driver_test() { # $1=remote name → prints latency and free space
  local remote="$1" t0 t1 latency free
  t0="$(date +%s%N)"
  if ! cloud_rclone lsd "${remote}:" --max-depth 1 >/dev/null 2>&1; then
    return 1
  fi
  t1="$(date +%s%N)"
  latency=$(( (t1 - t0) / 1000000 ))
  ui_ok "Connection OK"
  ui_kv "Latency" "${latency} ms"
  free="$(cloud_rclone about "${remote}:" 2>/dev/null | awk '/^Free:/ { print $2, $3; exit }')"
  ui_kv "Free space" "${free:-n/a}"
  return 0
}

# --- transfers ---------------------------------------------------------------

rclone_driver_upload() { # $1=local dir $2=remote dated subfolder
  local -a args=(copy "$1" "${RCLONE_REMOTE%/}/$2/" --create-empty-src-dirs)
  [[ -t 1 ]] && args+=(--progress)
  cloud_rclone "${args[@]}" 2>>"${MJIMS_ACTIVE_LOG:-/dev/null}"
}

rclone_driver_download() { # $1=remote dated subfolder $2=local target dir
  local -a args=(copy "${RCLONE_REMOTE%/}/$1/" "$2")
  [[ -t 1 ]] && args+=(--progress)
  cloud_rclone "${args[@]}" 2>>"${MJIMS_ACTIVE_LOG:-/dev/null}"
}

rclone_driver_list_dates() { # dated backup folders available on the remote
  cloud_rclone lsf --dirs-only "${RCLONE_REMOTE%/}/" 2>/dev/null \
    | sed 's|/$||' | sort -r || true
}

rclone_driver_retention() { # $1=days
  cloud_rclone delete --min-age "$1d" "${RCLONE_REMOTE%/}/" 2>/dev/null || true
  cloud_rclone rmdirs --leave-root "${RCLONE_REMOTE%/}/" 2>/dev/null || true
}

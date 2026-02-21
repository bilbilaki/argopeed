#!/usr/bin/env bash
set -euo pipefail

ACTION="${1:-install}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

SERVICE_PREFIX="argopeed"
GOPEED_SERVICE="${SERVICE_PREFIX}-gopeed.service"
SYNC_SERVICE="${SERVICE_PREFIX}-rclone-sync.service"

APP_DIR="/opt/${SERVICE_PREFIX}"
LIB_DIR="${APP_DIR}/lib"
CONF_DIR="/etc/${SERVICE_PREFIX}"
STATE_DIR="/var/lib/${SERVICE_PREFIX}"
ENV_FILE="${CONF_DIR}/${SERVICE_PREFIX}.env"

GOPEED_ZIP_URL="${GOPEED_ZIP_URL:-https://gopeed.com/api/download?tpl=gopeed-web-v1.9.1-linux-amd64.zip}"

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    echo "Run as root (try: sudo ./install-host-services.sh ${ACTION})" >&2
    exit 1
  fi
}

detect_service_user() {
  if [[ -n "${SERVICE_USER:-}" ]]; then
    echo "${SERVICE_USER}"
    return
  fi

  if [[ -n "${SUDO_USER:-}" && "${SUDO_USER}" != "root" ]]; then
    echo "${SUDO_USER}"
    return
  fi

  echo "${USER}"
}

install_deps() {
  if command -v apt-get >/dev/null 2>&1; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update
    apt-get install -y curl unzip ca-certificates rclone
  else
    echo "No apt-get detected. Please install dependencies manually: curl unzip rclone" >&2
  fi
}

install_gopeed_binary() {
  local tmpdir
  tmpdir="$(mktemp -d)"
  curl -fsSL "${GOPEED_ZIP_URL}" -o "${tmpdir}/gopeed.zip"
  unzip -q "${tmpdir}/gopeed.zip" -d "${tmpdir}"
  install -m 0755 "${tmpdir}"/*/gopeed /usr/local/bin/gopeed
  rm -rf "${tmpdir}"
}

write_env_file() {
  local service_user="$1"
  local service_home="$2"

  local downloads_dir="${DOWNLOADS_DIR:-${service_home}/Downloads}"
  local gopeed_storage_dir="${GOPEED_STORAGE_DIR:-${service_home}/.local/share/gopeed}"
  local gopeed_username="${GOPEED_USERNAME:-admin}"
  local gopeed_password="${GOPEED_PASSWORD:-123}"

  mkdir -p "${CONF_DIR}" "${downloads_dir}" "${gopeed_storage_dir}" "${STATE_DIR}" "${LIB_DIR}"
  chown -R "${service_user}:${service_user}" "${STATE_DIR}" "${gopeed_storage_dir}" "${downloads_dir}" "${APP_DIR}"

  install -m 0600 "${SCRIPT_DIR}/rclone.conf" "${CONF_DIR}/rclone.conf"
  install -m 0644 "${SCRIPT_DIR}/rclone_options.conf" "${CONF_DIR}/rclone_options.conf"
  install -m 0755 "${SCRIPT_DIR}/gopeed-rclone-sync.sh" "${LIB_DIR}/gopeed-rclone-sync.sh"

  cat >"${ENV_FILE}" <<ENVVARS
GOPEED_USERNAME=${gopeed_username}
GOPEED_PASSWORD=${gopeed_password}
GOPEED_API_URL=http://127.0.0.1:9999/api/v1/tasks?status=done
POLL_INTERVAL=20
DOWNLOADS_DIR=${downloads_dir}
RCLONE_CONFIG=${CONF_DIR}/rclone.conf
RCLONE_OPTIONS_FILE=${CONF_DIR}/rclone_options.conf
STATE_FILE=${STATE_DIR}/processed_tasks.txt
ENVVARS

  chmod 0600 "${ENV_FILE}"
}

write_services() {
  local service_user="$1"
  local service_home="$2"

  cat >"/etc/systemd/system/${GOPEED_SERVICE}" <<EOF_SERVICE1
[Unit]
Description=Argopeed Gopeed service
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${service_user}
WorkingDirectory=${service_home}
EnvironmentFile=${ENV_FILE}
ExecStart=/usr/local/bin/gopeed
Restart=always
RestartSec=3

[Install]
WantedBy=multi-user.target
EOF_SERVICE1

  cat >"/etc/systemd/system/${SYNC_SERVICE}" <<EOF_SERVICE2
[Unit]
Description=Argopeed rclone sync service
After=${GOPEED_SERVICE}
Requires=${GOPEED_SERVICE}

[Service]
Type=simple
User=${service_user}
EnvironmentFile=${ENV_FILE}
ExecStart=${LIB_DIR}/gopeed-rclone-sync.sh
Restart=always
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF_SERVICE2

  systemctl daemon-reload
  systemctl enable --now "${GOPEED_SERVICE}" "${SYNC_SERVICE}"
}

install_alias_bin() {
  install -m 0755 "${SCRIPT_DIR}/argopeed" "${APP_DIR}/argopeed"
  install -m 0755 "${SCRIPT_DIR}/install-host-services.sh" "${APP_DIR}/install-host-services.sh"
  cat > /usr/local/bin/argopeed <<'EOF_ALIAS'
#!/usr/bin/env bash
exec /opt/argopeed/argopeed "$@"
EOF_ALIAS
  chmod 0755 /usr/local/bin/argopeed
}

uninstall_all() {
  systemctl disable --now "${SYNC_SERVICE}" "${GOPEED_SERVICE}" 2>/dev/null || true
  rm -f "/etc/systemd/system/${GOPEED_SERVICE}" "/etc/systemd/system/${SYNC_SERVICE}"
  systemctl daemon-reload

  rm -f /usr/local/bin/argopeed
  rm -f /usr/local/bin/gopeed

  rm -rf "${APP_DIR}" "${CONF_DIR}" "${STATE_DIR}"

  echo "Uninstalled ${SERVICE_PREFIX} services and files."
}

main_install() {
  local service_user
  service_user="$(detect_service_user)"

  if ! id "${service_user}" >/dev/null 2>&1; then
    echo "User does not exist: ${service_user}" >&2
    exit 1
  fi

  local service_home
  service_home="$(getent passwd "${service_user}" | cut -d: -f6)"

  install_deps
  install_gopeed_binary
  install_alias_bin
  write_env_file "${service_user}" "${service_home}"
  write_services "${service_user}" "${service_home}"

  echo "Installed. Use: argopeed"
  echo "Status: systemctl status ${GOPEED_SERVICE} ${SYNC_SERVICE}"
}

require_root

case "${ACTION}" in
  install)
    main_install
    ;;
  uninstall)
    uninstall_all
    ;;
  *)
    echo "Usage: $0 [install|uninstall]" >&2
    exit 1
    ;;
esac

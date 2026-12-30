#!/usr/bin/env bash
# KostalMonitor Installer for Raspberry Pi OS / Debian / Ubuntu (64-bit)
# Copyright (c) 2026 Florian Fischer
# SPDX-License-Identifier: MIT
#
# Idempotent: safe to re-run to update an existing installation.

set -euo pipefail

APP_USER="kostal"
APP_GROUP="kostal"
SERVICE_NAME="kostal-monitor.service"
SERVICE_FILE="/etc/systemd/system/${SERVICE_NAME}"
CONFIG_FILE="/etc/kostal_monitor.conf"

REPO_URL="https://github.com/flottokarotto/kostalMonitor.git"
BRANCH="master"
INSTALL_DIR="/opt/kostalMonitor"
DATA_DIR="/var/lib/kostal-monitor"
HTTP_PORT="8080"
INVERTER_HOST=""
KSEM_HOST=""
SKIP_FRONTEND=0
UNINSTALL=0

ALIRE_VERSION="2.1.1"
GNAT_SPEC="gnat_native=14.2.1"
GPRBUILD_SPEC="gprbuild=25.0.1"

TMP_DIR=""
cleanup() {
  if [[ -n "${TMP_DIR}" && -d "${TMP_DIR}" ]]; then
    rm -rf "${TMP_DIR}"
  fi
}
trap cleanup EXIT

usage() {
  cat <<'EOF'
KostalMonitor Raspberry Pi / Debian / Ubuntu Installer

Usage:
  sudo ./deploy/install-rpi.sh [options]

Options:
  --inverter-host <ip>   Kostal inverter IP/hostname (written on initial config)
  --ksem-host <ip>       KSEM smart meter IP/hostname (written on initial config)
  --http-port <port>     HTTP/WebSocket server port (default: 8080)
  --install-dir <dir>    Installation directory (default: /opt/kostalMonitor)
  --data-dir <dir>       SQLite database directory (default: /var/lib/kostal-monitor)
  --repo <url>           Git repository URL (default: GitHub origin)
  --branch <branch>      Git branch or tag (default: master)
  --skip-frontend        Skip Node.js install and Vite build (use existing web/dist)
  --uninstall            Stop service and remove app & unit (keeps DB & config)
  -h, --help             Show this help and exit

Example:
  curl -fsSL https://raw.githubusercontent.com/flottokarotto/kostalMonitor/master/deploy/install-rpi.sh \
    | sudo bash -s -- --inverter-host 192.168.1.50 --ksem-host 192.168.1.100
EOF
}

log() {
  printf '\n\033[1;34m==>\033[0m \033[1m%s\033[0m\n' "$*"
}

warn() {
  printf '\033[1;33m[WARN]\033[0m %s\n' "$*" >&2
}

die() {
  printf '\033[1;31m[ERROR]\033[0m %s\n' "$*" >&2
  exit 1
}

require_arg() {
  if [[ $# -lt 2 || -z "${2}" ]]; then
    die "Option $1 requires a value."
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --inverter-host)
      require_arg "$@"
      INVERTER_HOST="$2"
      shift 2
      ;;
    --ksem-host)
      require_arg "$@"
      KSEM_HOST="$2"
      shift 2
      ;;
    --http-port)
      require_arg "$@"
      HTTP_PORT="$2"
      shift 2
      ;;
    --install-dir)
      require_arg "$@"
      INSTALL_DIR="$2"
      shift 2
      ;;
    --data-dir)
      require_arg "$@"
      DATA_DIR="$2"
      shift 2
      ;;
    --repo)
      require_arg "$@"
      REPO_URL="$2"
      shift 2
      ;;
    --branch)
      require_arg "$@"
      BRANCH="$2"
      shift 2
      ;;
    --skip-frontend)
      SKIP_FRONTEND=1
      shift
      ;;
    --uninstall)
      UNINSTALL=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "Unknown option: $1 (use --help for usage)"
      ;;
  esac
done

if [[ "${EUID}" -ne 0 ]]; then
  die "Please run as root (e.g. sudo $0 ...)."
fi

run_as_app() {
  local cmd="$1"
  if command -v runuser >/dev/null 2>&1; then
    runuser -u "${APP_USER}" -- bash -lc "${cmd}"
  else
    su -s /bin/bash "${APP_USER}" -c "${cmd}"
  fi
}

if [[ "${UNINSTALL}" -eq 1 ]]; then
  log "Uninstalling KostalMonitor service and application files"
  if command -v systemctl >/dev/null 2>&1; then
    systemctl stop "${SERVICE_NAME}" 2>/dev/null || true
    systemctl disable "${SERVICE_NAME}" 2>/dev/null || true
    rm -f "${SERVICE_FILE}"
    systemctl daemon-reload 2>/dev/null || true
  fi
  if [[ -d "${INSTALL_DIR}" ]]; then
    rm -rf "${INSTALL_DIR}"
    echo "Removed ${INSTALL_DIR}"
  fi
  echo "Preserved database directory: ${DATA_DIR}"
  echo "Preserved config file:        ${CONFIG_FILE}"
  echo "Done."
  exit 0
fi

# --- Pre-flight checks ---
if ! command -v apt-get >/dev/null 2>&1; then
  die "This installer requires a Debian-based distribution with apt-get (e.g. Raspberry Pi OS, Debian, Ubuntu)."
fi

if ! [[ "${HTTP_PORT}" =~ ^[0-9]+$ ]] || (( HTTP_PORT < 1 || HTTP_PORT > 65535 )); then
  die "Invalid --http-port value: ${HTTP_PORT}"
fi

ARCH="$(uname -m)"
case "${ARCH}" in
  aarch64|arm64)
    ALR_ARCH="aarch64"
    ;;
  x86_64|amd64)
    ALR_ARCH="x86_64"
    ;;
  armv7l|armv6l|armhf|i386|i686)
    die "Unsupported 32-bit architecture (${ARCH}). Prebuilt Alire & GNAT 14 toolchains require 64-bit Raspberry Pi OS / Linux (aarch64 or x86_64)."
    ;;
  *)
    die "Unsupported CPU architecture: ${ARCH}"
    ;;
esac

if [[ -r /proc/meminfo ]]; then
  MEM_KB="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)"
  SWAP_KB="$(awk '/^SwapTotal:/ {print $2}' /proc/meminfo)"
  TOTAL_MB=$(( (MEM_KB + SWAP_KB) / 1024 ))
  if (( TOTAL_MB < 1536 )); then
    warn "Low total memory detected (${TOTAL_MB} MB RAM + swap). Compiling AWS and Vite can hit OOM."
    warn "Consider adding temporary swap first, e.g.:"
    warn "  sudo fallocate -l 2G /swapfile && sudo chmod 600 /swapfile && sudo mkswap /swapfile && sudo swapon /swapfile"
  fi
fi

# --- Step 1: System dependencies ---
log "1/8 Installing system dependencies"
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
  git curl ca-certificates unzip make build-essential pkg-config libssl-dev xz-utils

# --- Step 2: Node.js 22 LTS ---
if [[ "${SKIP_FRONTEND}" -eq 0 ]]; then
  NODE_OK=0
  if command -v node >/dev/null 2>&1; then
    NODE_MAJOR="$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
    if [[ "${NODE_MAJOR}" =~ ^[0-9]+$ ]] && (( NODE_MAJOR >= 20 )); then
      NODE_OK=1
      log "2/8 Node.js $(node -v) already installed — skipping"
    fi
  fi
  if [[ "${NODE_OK}" -eq 0 ]]; then
    log "2/8 Installing Node.js 22 LTS (NodeSource)"
    curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
    apt-get install -y --no-install-recommends nodejs
  fi
else
  log "2/8 Skipping Node.js installation (--skip-frontend)"
fi

# --- Step 3: Dedicated service user & directories ---
log "3/8 Ensuring service user '${APP_USER}' and directories"
if ! getent group "${APP_GROUP}" >/dev/null 2>&1; then
  groupadd --system "${APP_GROUP}"
fi
if ! id -u "${APP_USER}" >/dev/null 2>&1; then
  useradd --system \
    --gid "${APP_GROUP}" \
    --home-dir "${DATA_DIR}" \
    --shell /usr/sbin/nologin \
    --create-home \
    "${APP_USER}"
fi
mkdir -p "${DATA_DIR}" "${INSTALL_DIR}"
chown "${APP_USER}:${APP_GROUP}" "${DATA_DIR}"
chmod 750 "${DATA_DIR}"

# --- Step 4: Alire 2.1.1 ---
ALR_OK=0
if command -v alr >/dev/null 2>&1; then
  ALR_VER="$(alr --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || echo 0.0.0)"
  ALR_MAJOR="${ALR_VER%%.*}"
  if [[ "${ALR_MAJOR}" =~ ^[0-9]+$ ]] && (( ALR_MAJOR >= 2 )); then
    ALR_OK=1
    log "4/8 Alire ${ALR_VER} already installed — skipping"
  fi
fi

if [[ "${ALR_OK}" -eq 0 ]]; then
  log "4/8 Installing Alire ${ALIRE_VERSION} (${ALR_ARCH})"
  TMP_DIR="$(mktemp -d)"
  ALR_ZIP="${TMP_DIR}/alr.zip"
  ALR_URL="https://github.com/alire-project/alire/releases/download/v${ALIRE_VERSION}/alr-${ALIRE_VERSION}-bin-${ALR_ARCH}-linux.zip"
  curl -fsSL "${ALR_URL}" -o "${ALR_ZIP}"
  unzip -q "${ALR_ZIP}" -d "${TMP_DIR}/alr"
  install -m 0755 "${TMP_DIR}/alr/bin/alr" /usr/local/bin/alr
fi

# --- Step 5: Clone or update repository ---
if [[ -d "${INSTALL_DIR}/.git" ]]; then
  log "5/8 Updating existing repository in ${INSTALL_DIR} (${BRANCH})"
  chown -R "${APP_USER}:${APP_GROUP}" "${INSTALL_DIR}"
  run_as_app "git -C '${INSTALL_DIR}' fetch --tags origin && git -C '${INSTALL_DIR}' checkout '${BRANCH}' && git -C '${INSTALL_DIR}' pull --ff-only origin '${BRANCH}'"
else
  if [[ -n "$(ls -A "${INSTALL_DIR}" 2>/dev/null || true)" ]]; then
    die "${INSTALL_DIR} exists and is not empty (and not a git checkout). Aborting."
  fi
  log "5/8 Cloning ${REPO_URL} (${BRANCH}) into ${INSTALL_DIR}"
  git clone --branch "${BRANCH}" "${REPO_URL}" "${INSTALL_DIR}"
  chown -R "${APP_USER}:${APP_GROUP}" "${INSTALL_DIR}"
fi

# --- Step 6: Build React frontend ---
if [[ "${SKIP_FRONTEND}" -eq 0 ]]; then
  log "6/8 Building React frontend -> ${INSTALL_DIR}/web/dist"
  run_as_app "cd '${INSTALL_DIR}/frontend' && (npm ci --no-audit --no-fund || npm install --no-audit --no-fund) && npm run build"
else
  log "6/8 Skipping React frontend build (--skip-frontend)"
  if [[ ! -f "${INSTALL_DIR}/web/dist/index.html" ]]; then
    warn "${INSTALL_DIR}/web/dist/index.html not found — API will run without the built UI."
  fi
fi

# --- Step 7: Build Ada backend (self-contained Alire toolchain under INSTALL_DIR/.alire) ---
# Keeping GNAT 14 inside INSTALL_DIR ensures libgnat-14.so/libgnarl-14.so remain
# readable under systemd hardening (ProtectHome=true, ProtectSystem=strict).
log "7/8 Building Ada backend (release profile, self-contained toolchain in ${INSTALL_DIR}/.alire)"
ALIRE_HOME="${INSTALL_DIR}/.alire"
mkdir -p "${ALIRE_HOME}/config" "${ALIRE_HOME}/share" "${ALIRE_HOME}/cache"
chown -R "${APP_USER}:${APP_GROUP}" "${ALIRE_HOME}"

run_as_app "
  set -euo pipefail
  export HOME='${ALIRE_HOME}'
  export XDG_CONFIG_HOME='${ALIRE_HOME}/config'
  export XDG_DATA_HOME='${ALIRE_HOME}/share'
  export XDG_CACHE_HOME='${ALIRE_HOME}/cache'
  export PATH='/usr/local/bin:\$PATH'
  cd '${INSTALL_DIR}'
  alr -n toolchain --select '${GNAT_SPEC}' '${GPRBUILD_SPEC}'
  alr -n build --release -- -XKOSTAL_BUILD_MODE=release
"

# --- Step 8: Configuration & systemd unit ---
log "8/8 Configuring ${CONFIG_FILE} and systemd unit ${SERVICE_NAME}"

if [[ ! -f "${CONFIG_FILE}" ]]; then
  if [[ -t 0 && -z "${INVERTER_HOST}" && -z "${KSEM_HOST}" ]]; then
    printf '\n'
    read -r -p "Kostal inverter IP/host (Enter to configure later): " INVERTER_HOST || true
    read -r -p "KSEM smart meter IP/host (Enter to configure later): " KSEM_HOST || true
  fi

  cp "${INSTALL_DIR}/kostal_monitor.conf.example" "${CONFIG_FILE}"

  sed -i "s|^db_path *=.*|db_path = ${DATA_DIR}/kostal_monitor.db|" "${CONFIG_FILE}"
  sed -i "s|^web_root *=.*|web_root = ${INSTALL_DIR}/web/dist|" "${CONFIG_FILE}"
  sed -i "s|^http_port *=.*|http_port = ${HTTP_PORT}|" "${CONFIG_FILE}"
  # Slightly longer flush interval reduces SD-card write amplification on Raspberry Pi
  sed -i "s|^flush_interval_ms *=.*|flush_interval_ms = 2000|" "${CONFIG_FILE}"

  if [[ -n "${INVERTER_HOST}" ]]; then
    sed -i "s|^inverter_host *=.*|inverter_host = ${INVERTER_HOST}|" "${CONFIG_FILE}"
  else
    sed -i "s|^inverter_host *=.*|inverter_host =|" "${CONFIG_FILE}"
  fi

  if [[ -n "${KSEM_HOST}" ]]; then
    sed -i "s|^ksem_host *=.*|ksem_host = ${KSEM_HOST}|" "${CONFIG_FILE}"
  else
    sed -i "s|^ksem_host *=.*|ksem_host =|" "${CONFIG_FILE}"
  fi

  chown "root:${APP_GROUP}" "${CONFIG_FILE}"
  chmod 0640 "${CONFIG_FILE}"
  echo "Created ${CONFIG_FILE}"
else
  echo "Keeping existing ${CONFIG_FILE} unchanged."
fi

cat > "${SERVICE_FILE}" <<EOF
[Unit]
Description=KostalMonitor - High-resolution Kostal Inverter & KSEM Modbus Monitor
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=${APP_USER}
Group=${APP_GROUP}
WorkingDirectory=${INSTALL_DIR}
ExecStart=${INSTALL_DIR}/bin/kostal_monitor --config ${CONFIG_FILE}
Restart=on-failure
RestartSec=5
KillSignal=SIGTERM
TimeoutStopSec=15

# Hardening
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadWritePaths=${DATA_DIR}

[Install]
WantedBy=multi-user.target
EOF

chmod 0644 "${SERVICE_FILE}"

if command -v systemctl >/dev/null 2>&1; then
  systemctl daemon-reload
  systemctl enable "${SERVICE_NAME}"
  systemctl restart "${SERVICE_NAME}"
  sleep 2
  systemctl --no-pager --lines=8 status "${SERVICE_NAME}" || true
else
  warn "systemctl not found — skipping service enable/start."
fi

LAN_IP="$(hostname -I 2>/dev/null | awk '{print $1}' || true)"
LAN_IP="${LAN_IP:-<raspberry-pi-ip>}"

cat <<EOF

----------------------------------------------------------------
KostalMonitor installation complete!

  Web UI / WS:  http://${LAN_IP}:${HTTP_PORT}
  Config file:  ${CONFIG_FILE}
  Database:     ${DATA_DIR}/kostal_monitor.db
  Logs:         journalctl -u kostal-monitor -f
  Restart:      sudo systemctl restart kostal-monitor
  Update:       Re-run this script
  Uninstall:    sudo ${INSTALL_DIR}/deploy/install-rpi.sh --uninstall
----------------------------------------------------------------
EOF
if [[ -z "${INVERTER_HOST}" && -z "${KSEM_HOST}" ]]; then
  echo "Note: Remember to set inverter_host / ksem_host in ${CONFIG_FILE} and restart kostal-monitor."
fi

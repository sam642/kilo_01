#!/usr/bin/env bash
#
# todo-app-deploy.sh
# Proxmox VE deployment script for the Vite + React Task Tracker
# Style inspired by https://community-scripts.org
#
# Usage (run on Proxmox VE host or inside a Debian/Ubuntu LXC):
#   bash -c "$(wget -qLO - https://raw.githubusercontent.com/<you>/todo-app/main/proxmox-deploy.sh)"
#
#   # fresh install
#   sudo bash proxmox-deploy.sh install
#
#   # update an existing installation
#   sudo bash proxmox-deploy.sh update
#
set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
APP_NAME="todo-app"
APP_DIR="/opt/${APP_NAME}"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/todo-app"
SERVICE_USER="www-data"
PORT="5173"
NODE_MAJOR="20"

# ---------------------------------------------------------------------------
# Colors & formatting (community-scripts style)
# ---------------------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
RESET='\033[0m'

info()  { printf "${BLUE}[INFO]${RESET}  %s\n" "$*"; }
ok()    { printf "${GREEN}[OK]${RESET}    %s\n" "$*"; }
warn()  { printf "${YELLOW}[WARN]${RESET}  %s\n" "$*"; }
err()   { printf "${RED}[ERR]${RESET}   %s\n" "$*" >&2; }
step()  { printf "\n${BOLD}${CYAN}==>${RESET} ${BOLD}%s${RESET}\n" "$*"; }

header() {
  cat <<EOF
${BOLD}${CYAN}
   ____                                  __          __
  / __ \____  ____  ____ ___  ___  _____/ /__  _____/ /_
 / /_/ / __ \/ __ \/ __ __ \/ _ \/ ___/ / _ \/ ___/ __/
/ _, _/ /_/ / /_/ / / / / / /  __/ /  / /  __(__  ) /_ 
/_/ |_|\____/\____/_/ /_/ /_/\___/_/  /_/\___/____/\__/ 
${RESET}${BOLD}Proxmox VE deploy script for ${APP_NAME}${RESET}
${BOLD}Vite + React Task Tracker${RESET}
EOF
}

require_root() {
  if [[ "${EUID}" -ne 0 ]]; then
    err "This script must be run as root (use sudo)."
    exit 1
  fi
}

detect_os() {
  if [[ -f /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    OS_ID="${ID}"
    OS_VERSION="${VERSION_ID}"
  else
    err "Unable to detect operating system."
    exit 1
  fi
  info "Detected OS: ${PRETTY_NAME:-${OS_ID} ${OS_VERSION}}"
}

# ---------------------------------------------------------------------------
# Prerequisites
# ---------------------------------------------------------------------------
install_prerequisites() {
  step "Installing prerequisites"

  export DEBIAN_FRONTEND=noninteractive

  apt-get update -qq
  apt-get install -y -qq \
    curl \
    ca-certificates \
    gnupg \
    lsb-release \
    git \
    nginx \
    >/dev/null 2>&1

  ok "Prerequisites installed."
}

# ---------------------------------------------------------------------------
# Node.js
# ---------------------------------------------------------------------------
install_nodejs() {
  step "Installing Node.js ${NODE_MAJOR}.x"

  if command -v node >/dev/null 2>&1; then
    local current
    current="$(node -v | sed 's/v//')"
    local current_major="${current%%.*}"
    if [[ "${current_major}" -ge "${NODE_MAJOR}" ]]; then
      ok "Node.js ${current} already installed (>= v${NODE_MAJOR})."
      return 0
    fi
    warn "Existing Node.js ${current} is older than v${NODE_MAJOR}; upgrading."
  fi

  # NodeSource setup
  if [[ ! -f /etc/apt/sources.list.d/nodesource.list ]]; then
    curl -fsSL "https://deb.nodesource.com/setup_${NODE_MAJOR}.x" | bash -
  fi

  apt-get install -y -qq nodejs >/dev/null 2>&1
  ok "Node.js $(node -v) installed."
}

# ---------------------------------------------------------------------------
# App deployment
# ---------------------------------------------------------------------------
deploy_app() {
  step "Deploying ${APP_NAME} to ${APP_DIR}"

  if [[ ! -d "${SRC_DIR}" ]]; then
    err "Source directory not found: ${SRC_DIR}"
    err "Run this script from alongside the todo-app folder, or adjust SRC_DIR."
    exit 1
  fi

  mkdir -p "${APP_DIR}"
  rm -rf "${APP_DIR:?}"/*
  cp -a "${SRC_DIR}/." "${APP_DIR}/"

  # Remove dev-only artifacts that shouldn't ship
  rm -rf "${APP_DIR}/node_modules" "${APP_DIR}/package-lock.json"

  ok "Application files copied to ${APP_DIR}."
}

install_dependencies() {
  step "Installing production dependencies"

  (
    cd "${APP_DIR}"
    npm install --omit=dev --silent
    npm install --save-dev vite @vitejs/plugin-react >/dev/null 2>&1
  )

  ok "Dependencies installed."
}

build_app() {
  step "Building production bundle"

  (
    cd "${APP_DIR}"
    npm run build
  )

  ok "Build complete -> ${APP_DIR}/dist"
}

configure_nginx() {
  step "Configuring nginx reverse/static server"

  local nginx_conf="/etc/nginx/sites-available/${APP_NAME}"
  local nginx_enabled="/etc/nginx/sites-enabled/${APP_NAME}"

  cat > "${nginx_conf}" <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;

    root ${APP_DIR}/dist;
    index index.html;

    location / {
        try_files \$uri \$uri/ /index.html;
    }

    location /api/ {
        proxy_pass http://127.0.0.1:${PORT};
        proxy_http_version 1.1;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host \$host;
        proxy_cache_bypass \$http_upgrade;
    }

    access_log /var/log/nginx/${APP_NAME}-access.log;
    error_log  /var/log/nginx/${APP_NAME}-error.log;
}
EOF

  ln -sf "${nginx_conf}" "${nginx_enabled}"
  # Remove default site if it would conflict
  if [[ -L /etc/nginx/sites-enabled/default ]]; then
    rm -f /etc/nginx/sites-enabled/default
  fi

  nginx -t >/dev/null 2>&1
  systemctl enable --now nginx >/dev/null 2>&1 || service nginx start >/dev/null 2>&1

  ok "nginx configured and running on port 80."
}

create_service_user() {
  if ! id "${SERVICE_USER}" >/dev/null 2>&1; then
    useradd --system --shell /usr/sbin/nologin "${SERVICE_USER}"
  fi
  chown -R "${SERVICE_USER}:${SERVICE_USER}" "${APP_DIR}"
  ok "Ownership set to ${SERVICE_USER}:${SERVICE_USER}."
}

# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------
cmd_install() {
  header
  require_root
  detect_os
  install_prerequisites
  install_nodejs
  deploy_app
  install_dependencies
  build_app
  create_service_user
  configure_nginx

  local ip
  ip="$(hostname -I 2>/dev/null | awk '{print $1}' || echo 'localhost')"

  cat <<EOF

${BOLD}${GREEN}Installation complete!${RESET}

  ${BOLD}App:${RESET}       ${APP_NAME}
  ${BOLD}Directory:${RESET} ${APP_DIR}
  ${BOLD}URL:${RESET}       http://${ip}/

${YELLOW}Tips:${RESET}
  - Update later:  sudo bash $0 update
  - View logs:     sudo journalctl -u nginx -f   (or: sudo tail -f /var/log/nginx/${APP_NAME}-error.log)
  - Rebuild:       sudo bash $0 rebuild

EOF
}

cmd_update() {
  header
  require_root
  detect_os

  if [[ ! -d "${APP_DIR}" ]]; then
    err "${APP_DIR} not found. Run 'install' first."
    exit 1
  fi

  step "Updating ${APP_NAME}"

  # Preserve node_modules if present for speed, but force clean install of deps
  (
    cd "${APP_DIR}"
    npm install --omit=dev --silent
  )

  build_app
  create_service_user
  systemctl reload nginx >/dev/null 2>&1 || service nginx reload >/dev/null 2>&1

  ok "${APP_NAME} updated and reloaded."
}

cmd_rebuild() {
  header
  require_root
  step "Rebuilding ${APP_NAME}"
  build_app
  systemctl reload nginx >/dev/null 2>&1 || service nginx reload >/dev/null 2>&1
  ok "${APP_NAME} rebuilt."
}

cmd_status() {
  header
  if [[ -d "${APP_DIR}" ]]; then
    ok "${APP_NAME} is installed at ${APP_DIR}"
    if systemctl is-active --quiet nginx 2>/dev/null; then
      ok "nginx is running"
    else
      warn "nginx is not running"
    fi
    if [[ -f "${APP_DIR}/dist/index.html" ]]; then
      ok "Production build present"
    else
      warn "No production build found (run 'rebuild')"
    fi
  else
    warn "${APP_NAME} is not installed."
  fi
}

# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------
usage() {
  cat <<EOF
Usage: $0 [install|update|rebuild|status]

  (no args)   Full install: prerequisites, Node.js, app, build, nginx
              (if already installed, performs an update instead)
  install     Fresh install
  update      Update an existing installation and rebuild
  rebuild     Rebuild the production bundle only
  status      Show installation status

EOF
  exit 1
}

ACTION="${1:-install}"

# If already installed and no explicit action given, treat as an update.
if [[ "${ACTION}" == "install" && -d "${APP_DIR}" ]]; then
  ACTION="update"
  warn "${APP_DIR} already exists; performing update instead of fresh install."
fi

case "${ACTION}" in
  install)  cmd_install ;;
  update)   cmd_update ;;
  rebuild)  cmd_rebuild ;;
  status)   cmd_status ;;
  *)        usage ;;
esac

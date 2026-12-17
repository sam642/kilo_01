#!/usr/bin/env bash
#
# install/todo-app-install.sh
# Guest-side provisioning script for todo-app LXC
# Runs inside the newly provisioned Debian LXC.
# Modeled on https://community-scripts.org/scripts
#
# Usage:
#   bash install/todo-app-install.sh install   # fresh install
#   bash install/todo-app-install.sh update    # update existing
#

set -euo pipefail

# ---------------------------------------------------------------------------
# Variables (guarded for unattended / pre-seeded runs)
# ---------------------------------------------------------------------------
var_app="todo-app"
var_github_owner="${GITHUB_OWNER:-YOUR_GITHUB_USERNAME}"
var_github_repo="${GITHUB_REPO:-todo-app}"
var_github_branch="${GITHUB_BRANCH:-main}"
var_install_dir="/opt/${var_app}"
var_www_dir="/var/www/${var_app}"
var_port="80"
var_node_major="20"

# ---------------------------------------------------------------------------
# Colors
# ---------------------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
BOLD='\033[1m'
RESET='\033[0m'

# ---------------------------------------------------------------------------
# Message helpers
# ---------------------------------------------------------------------------
msg_info()  { printf "  ${BLUE}[INFO]${RESET}  %s\n" "$*"; }
msg_ok()    { printf "  ${GREEN}[OK]${RESET}    %s\n" "$*"; }
msg_warn()  { printf "  ${YELLOW}[WARN]${RESET}  %s\n" "$*"; }
msg_error() { printf "  ${RED}[ERR]${RESET}   %s\n" "$*" >&2; }

# ---------------------------------------------------------------------------
# Guarded interactive prompts
#   - check [[ -z "${var_name:-}" ]] first
#   - prompt only when empty
#   - apply a safe default
# ---------------------------------------------------------------------------
prompt_var() {
  local var_name="$1"
  local prompt_text="$2"
  local default="$3"
  local current="${!var_name:-}"
  if [[ -z "${current}" || "${current}" == "YOUR_GITHUB_USERNAME" ]]; then
    if [[ -t 0 ]]; then
      read -r -p "${prompt_text} [${default}]: " current || true
    else
      current=""
    fi
    current="${current:-${default}}"
    printf -v "${var_name}" '%s' "${current}"
  fi
  msg_info "${var_name}=${!var_name}"
}

# ---------------------------------------------------------------------------
# install_os_packages
# ---------------------------------------------------------------------------
install_os_packages() {
  msg_info "Installing OS packages..."
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq \
    curl \
    ca-certificates \
    gnupg \
    lsb-release \
    git \
    nginx \
    build-essential \
    >/dev/null 2>&1
  msg_ok "OS packages installed."
}

# ---------------------------------------------------------------------------
# install_nodejs
# ---------------------------------------------------------------------------
install_nodejs() {
  msg_info "Installing Node.js ${var_node_major}.x..."
  if command -v node >/dev/null 2>&1; then
    local current_major
    current_major="$(node -v | sed 's/v//' | cut -d. -f1)"
    if [[ "${current_major}" -ge "${var_node_major}" ]]; then
      msg_ok "Node.js $(node -v) already installed."
      return 0
    fi
    msg_warn "Existing Node.js is older than v${var_node_major}; upgrading."
  fi
  if [[ ! -f /etc/apt/sources.list.d/nodesource.list ]]; then
    curl -fsSL "https://deb.nodesource.com/setup_${var_node_major}.x" | bash -
  fi
  apt-get install -y -qq nodejs >/dev/null 2>&1
  msg_ok "Node.js $(node -v) installed."
}

# ---------------------------------------------------------------------------
# fetch_source
# ---------------------------------------------------------------------------
fetch_source() {
  msg_info "Fetching ${var_app} source from GitHub..."
  if [[ -d "${var_install_dir}/.git" ]]; then
    (
      cd "${var_install_dir}"
      git pull --ff-only
    )
  else
    git clone \
      --branch "${var_github_branch}" \
      --depth 1 \
      "https://github.com/${var_github_owner}/${var_github_repo}.git" \
      "${var_install_dir}"
  fi
  msg_ok "Source fetched to ${var_install_dir}."
}

# ---------------------------------------------------------------------------
# build_app
# ---------------------------------------------------------------------------
build_app() {
  msg_info "Installing dependencies and building production bundle..."
  (
    cd "${var_install_dir}"
    npm ci --omit=dev --silent 2>/dev/null || npm install --omit=dev --silent
    # Vite and the React plugin are required for the build step
    npm install --save-dev vite @vitejs/plugin-react --silent
    npm run build
  )
  msg_ok "Build complete -> ${var_install_dir}/dist"
}

# ---------------------------------------------------------------------------
# deploy_static
# ---------------------------------------------------------------------------
deploy_static() {
  msg_info "Deploying static files to ${var_www_dir}..."
  mkdir -p "${var_www_dir}"
  cp -a "${var_install_dir}/dist/." "${var_www_dir}/"
  chown -R www-data:www-data "${var_www_dir}"
  chmod -R 755 "${var_www_dir}"
  msg_ok "Static files deployed."
}

# ---------------------------------------------------------------------------
# configure_nginx
# ---------------------------------------------------------------------------
configure_nginx() {
  msg_info "Configuring nginx..."
  cat > "/etc/nginx/sites-available/${var_app}" <<EOF
server {
    listen ${var_port} default_server;
    listen [::]:${var_port} default_server;
    server_name _;

    root ${var_www_dir};
    index index.html;

    location / {
        try_files \$uri \$uri/ /index.html;
    }

    access_log /var/log/nginx/${var_app}-access.log;
    error_log  /var/log/nginx/${var_app}-error.log;
}
EOF
  ln -sf "/etc/nginx/sites-available/${var_app}" "/etc/nginx/sites-enabled/${var_app}"
  if [[ -L /etc/nginx/sites-enabled/default ]]; then
    rm -f /etc/nginx/sites-enabled/default
  fi
  nginx -t
  systemctl enable --now nginx
  msg_ok "nginx configured and running on port ${var_port}."
}

# ---------------------------------------------------------------------------
# cleanup
# ---------------------------------------------------------------------------
cleanup() {
  msg_info "Cleaning up build caches..."
  rm -rf "${var_install_dir}/node_modules" "${var_install_dir}/package-lock.json"
  apt-get autoremove -y -qq >/dev/null 2>&1 || true
  apt-get clean >/dev/null 2>&1 || true
  msg_ok "Cleanup complete."
}

# ---------------------------------------------------------------------------
# post_install_message
# ---------------------------------------------------------------------------
post_install_message() {
  local ip
  ip="$(hostname -I 2>/dev/null | awk '{print $1}' || echo 'localhost')"
  cat <<EOF

${BOLD}${GREEN}Installation complete!${RESET}

  ${BOLD}App:${RESET}       ${var_app}
  ${BOLD}Directory:${RESET} ${var_install_dir}
  ${BOLD}Web root:${RESET}  ${var_www_dir}
  ${BOLD}URL:${RESET}       http://${ip}/

${YELLOW}Next steps:${RESET}
  - Open http://${ip}/ in your browser
  - To update later, rerun this script (it pulls and rebuilds)
  - Nginx logs: /var/log/nginx/${var_app}-error.log

EOF
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
main() {
  local action="${1:-install}"

  case "${action}" in
    install)
      # Guarded prompts for unattended / pre-seeded runs
      prompt_var var_github_owner "GitHub owner" "${var_github_owner}"
      prompt_var var_github_repo "GitHub repository" "${var_github_repo}"
      prompt_var var_github_branch "GitHub branch" "${var_github_branch}"

      install_os_packages
      install_nodejs
      fetch_source
      build_app
      deploy_static
      configure_nginx
      cleanup
      post_install_message
      ;;
    update)
      msg_info "Updating ${var_app}..."
      fetch_source
      build_app
      deploy_static
      cleanup
      systemctl reload nginx
      msg_ok "${var_app} updated."
      ;;
    *)
      echo "Usage: $0 {install|update}"
      exit 1
      ;;
  esac
}

main "$@"

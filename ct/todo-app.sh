#!/usr/bin/env bash
#
# ct/todo-app.sh
# Proxmox VE LXC container script for todo-app
# Modeled on https://community-scripts.org/scripts
#
# Creates an unprivileged Debian LXC that builds and serves the
# Vite + React Task Tracker (todo-app) via nginx.
#
# Usage:
#   In a community-scripts environment this is sourced by the shared
#   engine. Standalone, run: bash ct/todo-app.sh
#

set -euo pipefail

# ---------------------------------------------------------------------------
# Container variables (lowercase, community-scripts convention)
# ---------------------------------------------------------------------------
var_cpu="2"
var_ram="2048"
var_disk="8"
var_os="debian"
var_version="12"
var_tags="todo-app react vite nodejs nginx"
var_unprivileged=1
var_app="todo-app"
var_port="80"
var_github_owner="YOUR_GITHUB_USERNAME"
var_github_repo="todo-app"
var_github_branch="main"
var_storage="local-lvm"

# ---------------------------------------------------------------------------
# Message helpers (mirror community-scripts engine style)
# ---------------------------------------------------------------------------
msg_info()  { printf "  \033[1;34m[INFO]\033[0m %s\n" "$*"; }
msg_ok()    { printf "  \033[1;32m[OK]\033[0m   %s\n" "$*"; }
msg_error() { printf "  \033[1;31m[ERR]\033[0m  %s\n" "$*" >&2; }

# ---------------------------------------------------------------------------
# Source shared engine (community-scripts) when available
# ---------------------------------------------------------------------------
if [[ -n "${CT_LIB_DIR:-}" && -f "${CT_LIB_DIR}/pct-lib.sh" ]]; then
  # shellcheck source=../lib/pct-lib.sh
  source "${CT_LIB_DIR}/pct-lib.sh"
elif [[ -f /usr/local/share/proxmox-scripts/lib/pct-lib.sh ]]; then
  # shellcheck source=/usr/local/share/proxmox-scripts/lib/pct-lib.sh
  source /usr/local/share/proxmox-scripts/lib/pct-lib.sh
fi

# ---------------------------------------------------------------------------
# description - human-readable container description
# ---------------------------------------------------------------------------
description() {
  cat <<EOF
${var_app} - Vite + React Task Tracker

A simple task tracker with add, toggle complete, delete, and filter
(All / Active / Completed) features, localStorage persistence, and
clean responsive styling. Served by nginx on port ${var_port}.

Container variables:
  var_cpu              = ${var_cpu}
  var_ram              = ${var_ram} MB
  var_disk             = ${var_disk} GB
  var_os               = ${var_os} ${var_version}
  var_unprivileged     = ${var_unprivileged}
  var_github_owner     = ${var_github_owner}
  var_github_repo      = ${var_github_repo}
  var_github_branch    = ${var_github_branch}
EOF
}

# ---------------------------------------------------------------------------
# update_script - in-container upgrade flow
# ---------------------------------------------------------------------------
update_script() {
  msg_info "Updating ${var_app} inside container..."
  if [[ -f /root/todo-app-install.sh ]]; then
    bash /root/todo-app-install.sh update
  else
    msg_error "Guest installer not found at /root/todo-app-install.sh"
    return 1
  fi
  msg_ok "${var_app} update complete."
}

# ---------------------------------------------------------------------------
# start - entry point
# ---------------------------------------------------------------------------
start() {
  if declare -f start >/dev/null 2>&1; then
    : # engine-provided start() already defined
  else
    msg_info "Provisioning ${var_app} LXC container..."
  fi
}

# ---------------------------------------------------------------------------
# build_container - create and configure the LXC
# ---------------------------------------------------------------------------
build_container() {
  if declare -f build_container >/dev/null 2>&1; then
    : # engine-provided build_container() already defined
  else
    msg_info "Build steps for ${var_app} container:"
    cat <<EOF

  1. Create the LXC (community-scripts engine handles pct create/start).
  2. Copy install/todo-app-install.sh into the container.
  3. Run inside the container:
       bash /root/todo-app-install.sh install

EOF
  fi
}

# ---------------------------------------------------------------------------
# Lifecycle (community-scripts convention order)
# ---------------------------------------------------------------------------
start
build_container
description

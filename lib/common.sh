# shellcheck shell=bash
# Shared helpers for the setup scripts.
# Source this from each script: . "$SCRIPT_DIR/../lib/common.sh"

# --- Output helpers ---------------------------------------------------------

_c_cyan='\033[1;36m'
_c_dim='\033[2m'
_c_green='\033[1;32m'
_c_yellow='\033[1;33m'
_c_red='\033[1;31m'
_c_reset='\033[0m'

section() { printf '\n'"${_c_cyan}"'=== %s ==='"${_c_reset}"'\n' "$1"; }
info()    { printf "${_c_dim}"'%s'"${_c_reset}"'\n' "$1"; }
ok()      { printf "${_c_green}"'✓ %s'"${_c_reset}"'\n' "$1"; }
warn()    { printf "${_c_yellow}"'⚠ %s'"${_c_reset}"'\n' "$1" >&2; }
err()     { printf "${_c_red}"'✗ %s'"${_c_reset}"'\n' "$1" >&2; }
skip()    { printf "${_c_dim}"'  · skip: %s'"${_c_reset}"'\n' "$1"; }

# --- Manual-step collector --------------------------------------------------
# Scripts call queue_manual "Do X". setup.sh prints the list at the end.

MANUAL_STEPS_FILE="${MANUAL_STEPS_FILE:-${XDG_RUNTIME_DIR:-/tmp}/fedora-creator-setup-manual-steps.txt}"

queue_manual() {
  printf '  [ ] %s\n' "$1" >> "$MANUAL_STEPS_FILE"
  warn "Manual step queued: $1"
}

reset_manual_steps() { : > "$MANUAL_STEPS_FILE"; }

# --- Checks -----------------------------------------------------------------

# require_fedora — exit unless this machine runs Fedora.
require_fedora() {
  local id
  id=$(. /etc/os-release 2>/dev/null; printf '%s' "${ID:-unknown}")
  if [ "$id" != fedora ]; then
    err "These scripts run on Fedora only. This machine is ${id}."
    exit 3
  fi
}

command_exists() { command -v "$1" >/dev/null 2>&1; }

# has_gpu <pci-vendor-id> — true if a display controller from that vendor is
# present (10de NVIDIA, 1002 AMD, 8086 Intel).
has_gpu() { lspci -d "$1:" 2>/dev/null | grep -qiE 'vga|3d|display'; }

# --- Package helpers (all idempotent) ---------------------------------------

rpm_installed() { rpm -q "$1" >/dev/null 2>&1; }

# dnf_install <pkg ...> — install the packages not yet installed.
dnf_install() {
  local missing=() p
  for p in "$@"; do
    rpm_installed "$p" || missing+=("$p")
  done
  if [ ${#missing[@]} -eq 0 ]; then
    skip "all already installed: $*"
    return 0
  fi
  info "dnf install: ${missing[*]}"
  sudo dnf install -y "${missing[@]}"
}

# flatpak_install <app-id> — install from Flathub (system-wide) if not present.
flatpak_install() {
  if flatpak info "$1" >/dev/null 2>&1; then
    skip "flatpak already installed: $1"
    return 0
  fi
  info "flatpak install: $1"
  flatpak install --system -y --noninteractive flathub "$1"
}

# --- System-wide tool installs (/opt + /usr/local/bin) ----------------------
# Pinned tarball and source-built tools live in /opt so every user can run them:
#   /opt/<tool>/<tool>-<version>/   versioned install, root-owned
#   /opt/<tool>/current             link to the pinned version
#   /usr/local/bin/<cmd>            link into /opt/<tool>/current
# Bumping a pin installs the new version beside the old one and moves the link.

opt_dir()     { printf '/opt/%s/%s-%s' "$1" "$1" "$2"; }
opt_current() { printf '/opt/%s/current' "$1"; }

# opt_place <src> <dest> — move a staged tree into /opt as root, world-readable,
# with /opt's SELinux label (mv keeps the label of the place it came from).
opt_place() {
  local src="$1" dest="$2"
  if sudo test -e "$dest"; then
    err "$dest already exists without its binary (an interrupted install?); remove it and re-run"
    return 1
  fi
  sudo install -d -m 755 "$(dirname "$dest")"
  sudo mv "$src" "$dest"
  sudo chown -R root:root "$dest"
  sudo chmod -R u+rwX,go+rX,go-w "$dest"
  if command_exists restorecon; then
    sudo restorecon -R "$dest"
  fi
}

# opt_activate <tool> <version> — point /opt/<tool>/current at that version.
opt_activate() {
  local link dir
  link="$(opt_current "$1")"
  dir="$(opt_dir "$1" "$2")"
  if [ "$(readlink "$link" 2>/dev/null)" != "$dir" ]; then
    sudo ln -sfn "$dir" "$link"
    ok "$link -> $dir"
  else
    skip "$link already -> $dir"
  fi
}

# opt_link_bin <cmd> <target> — /usr/local/bin/<cmd> -> target.
opt_link_bin() {
  local link="/usr/local/bin/$1"
  if [ "$(readlink "$link" 2>/dev/null)" != "$2" ]; then
    sudo ln -sfn "$2" "$link"
    ok "$link -> $2"
  else
    skip "$link already -> $2"
  fi
}

# --- Sudo -------------------------------------------------------------------

# require_sudo — ask for the sudo password once, then keep it fresh until the
# calling shell exits.
require_sudo() {
  if ! sudo -n true 2>/dev/null; then
    info "Most steps need sudo. You'll be asked for your password once now."
    sudo -v
  fi
  ( while true; do sudo -n true; sleep 60; kill -0 "$$" 2>/dev/null || exit; done ) 2>/dev/null &
}

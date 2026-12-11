#!/usr/bin/env bash
# Step 10: system base.
#
# - RPM Fusion repos (free + nonfree)
# - Full ffmpeg from RPM Fusion (Fedora's ffmpeg-free lacks H.264/HEVC/AAC)
# - NVIDIA driver + CUDA, only if an NVIDIA GPU is present
# - AMD full VA-API codecs, only if an AMD GPU is present
# - Intel Arc discrete GPU runtime power management, only if one is present
# - Build tools the source builds in step 20 need
# - Remove ibus-typing-booster (it eats Tab presses)
# - Firmware check (fwupd)
#
# Idempotent: safe to re-run.

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/../lib/common.sh"
require_fedora
require_sudo

section "RPM Fusion repos"
if rpm_installed rpmfusion-free-release && rpm_installed rpmfusion-nonfree-release; then
  skip "rpmfusion already installed"
else
  fedora_ver="$(rpm -E %fedora)"
  sudo dnf install -y \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-${fedora_ver}.noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-${fedora_ver}.noarch.rpm"
  ok "rpmfusion enabled"
fi

section "Full ffmpeg (RPM Fusion)"
# Fedora ships ffmpeg-free, built without patent-encumbered codecs; RPM
# Fusion's ffmpeg has them all. The swap is RPM Fusion's documented path.
if rpm_installed ffmpeg; then
  skip "ffmpeg (RPM Fusion) already installed"
elif rpm_installed ffmpeg-free; then
  sudo dnf swap -y ffmpeg-free ffmpeg --allowerasing
  ok "ffmpeg-free swapped for RPM Fusion's ffmpeg"
else
  dnf_install ffmpeg
fi

section "NVIDIA driver"
if ! has_gpu 10de; then
  skip "no NVIDIA GPU detected"
elif rpm_installed akmod-nvidia && rpm_installed xorg-x11-drv-nvidia-cuda; then
  skip "nvidia driver packages already installed"
else
  dnf_install akmod-nvidia xorg-x11-drv-nvidia-cuda
  warn "akmod builds the kernel module in the background."
  queue_manual "Wait until 'modinfo -F version nvidia' prints a version, THEN reboot. After the reboot, 'nvidia-smi' should list the GPU. With Secure Boot on, see rpmfusion.org/Howto/Secure%20Boot first."
fi

section "AMD VA-API full codecs"
# Fedora's mesa-va-drivers has H.264/HEVC hardware decode removed, so some
# camera video plays black. RPM Fusion's freeworld build keeps them.
if ! has_gpu 1002; then
  skip "no AMD GPU detected"
elif rpm_installed mesa-va-drivers-freeworld; then
  skip "mesa-va-drivers-freeworld already installed"
else
  sudo dnf swap -y mesa-va-drivers mesa-va-drivers-freeworld
  ok "mesa-va-drivers-freeworld installed"
fi

section "Intel Arc discrete GPU power management"
# The i915 driver leaves discrete Arc GPUs (PCI class 0x0380) always on, so
# they never suspend: several watts at idle. 'auto' lets them sleep.
arc_rule=/etc/udev/rules.d/80-intel-dgpu-runtime-pm.rules
arc_rule_content='ACTION=="add|bind", SUBSYSTEM=="pci", ATTR{vendor}=="0x8086", ATTR{class}=="0x038000", ATTR{power/control}="auto"'
if ! lspci -d 8086::0380 2>/dev/null | grep -q .; then
  skip "no Intel discrete GPU detected"
elif [ "$(cat "$arc_rule" 2>/dev/null)" = "$arc_rule_content" ]; then
  skip "udev rule already installed"
else
  printf '%s\n' "$arc_rule_content" | sudo tee "$arc_rule" >/dev/null
  sudo udevadm control --reload
  ok "udev rule installed (takes effect at next boot)"
fi

section "Build tools"
dnf_install make gcc gcc-c++ cmake ninja-build pkgconf-pkg-config git curl wget \
  unzip xz python3-pip wl-clipboard fwupd

section "Remove ibus-typing-booster"
# Fedora Workstation installs it; it holds Tab, so the first Tab after a
# pause is lost (shell completion, Alt+Tab).
if rpm_installed ibus-typing-booster; then
  sudo dnf remove -y ibus-typing-booster
  ok "ibus-typing-booster removed (log out and back in to finish)"
else
  skip "ibus-typing-booster not installed"
fi

section "Firmware"
if command_exists fwupdmgr; then
  sudo fwupdmgr refresh --force >/dev/null 2>&1 || warn "fwupd refresh failed (network?)"
  if fwupdmgr get-updates >/dev/null 2>&1; then
    queue_manual "Firmware updates are available: run 'fwupdmgr get-updates', then 'sudo fwupdmgr update'"
  else
    ok "firmware up to date"
  fi
else
  skip "fwupd not present"
fi

ok "Step 10 (system base) done."

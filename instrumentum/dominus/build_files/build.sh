#!/bin/bash
# ==============================================================================
# legion dominus - game server fleet host
#
# Minimal substrate for rootless quadlet game servers. Wine + 32-bit
# multilib for legacy server binaries. steamcmd is NOT baked here -
# it self-updates, so it installs post-deploy into /var (see
# dominus-steamcmd.service). No dev tooling; one third-party repo
# (RPM Fusion, for the Pascal nvidia kmod only).
# ==============================================================================

set -ouex pipefail

# Copy system_files
cp -avf "/ctx/system_files"/. /

### Fleet policy
#
# Built directly from ucore, NOT the legion base - fleet policy is
# reapplied here by hand. Keep in sync with base build_files/build.sh
# and horreum when fleet policy changes. Tailnet membership is
# load-bearing: the gameservers firewall zone is source-bound to
# the tailnet range (100.64.0.0/10), and ucore ships tailscale
# without enabling it.
dnf5 install -y \
    tailscale

### Substrate packages

# Legacy server binaries: wine for Windows dedicated servers,
# 32-bit multilib for ancient Linux natives
dnf5 install -y \
    wine \
    glibc.i686

# Session management for attach-and-debug
dnf5 install -y \
    tmux

# Console dashboard (tty1 hardware monitor) + sensor reading
dnf5 install -y \
    btop \
    lm_sensors

### NVIDIA proprietary driver - GTX 1060 (Pascal)
#
# ucore blacklists nouveau and ships no nvidia module. Pascal is not
# covered by nvidia-open (Turing+ only), so use the 580 legacy branch
# from RPM Fusion - the last branch supporting Pascal (595+ dropped it).
# The kmod is prebuilt at image build time against the image kernel, and
# akmods stays enabled so a future kernel in a new image gets rebuilt at
# boot (kernel-devel is kept installed for that). Secure Boot is off on
# this node, so the unsigned module loads. nvidia-drm modeset=1 (see
# system_files/etc/modprobe.d/99-legion-nvidia.conf) keeps the console at
# native resolution; nvidia-container-toolkit + nvidia-cdi-refresh
# generate the CDI spec (/etc/cdi/nvidia.yaml) that game/LLM containers
# inject via --device nvidia.com/gpu=all (e.g. phi-server).
dnf5 install -y \
    "https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm" \
    "https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$(rpm -E %fedora).noarch.rpm"

# nvidia-container-toolkit lives in NVIDIA's libnvidia-container repo
# (not the cuda repo, not rpmfusion); dnf5 install can't take a .repo
# URL, so add it via config-manager
dnf5 config-manager addrepo --from-repofile="https://nvidia.github.io/libnvidia-container/stable/rpm/nvidia-container-toolkit.repo"

KVER="$(rpm -q kernel --qf '%{version}-%{release}.%{arch}')"
dnf5 install -y \
    "kernel-devel-${KVER}" \
    gcc make akmods \
    akmod-nvidia-580xx \
    xorg-x11-drv-nvidia-580xx \
    nvidia-container-toolkit

# Prebuild the kmod into the image for the image's own kernel (in a
# container build, uname -r is the host kernel, so pass it explicitly)
akmods --force --kernels "${KVER}"

### Services

# Tailscale daemon (enrollment state persists in /var across image updates)
systemctl enable tailscaled

# kmod rebuilds if a new image kernel lacks a matching module
systemctl enable akmods

# Regenerate the CDI spec (/etc/cdi/nvidia.yaml) when /dev/nvidia* appear
systemctl enable nvidia-cdi-refresh.path

# Steamcmd bootstrap (post-deploy, checksum-verified)
systemctl enable dominus-steamcmd.service

# Console dashboard on tty1 (getty@tty1 is masked via system_files;
# login stays available on tty2+ and over SSH)
systemctl enable dominus-console.service
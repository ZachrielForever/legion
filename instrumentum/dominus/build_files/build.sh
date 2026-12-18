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
# covered by nvidia-open (Turing+ only), and the 580+ module rejects
# pre-Turing GPUs at probe time (no GSP on GP106), so use the 470
# legacy branch from RPM Fusion - the one that still drives Pascal.
# The kmod is prebuilt at image build time against the image kernel
# (verified to compile on the current ucore kernel). Secure Boot is off on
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

# akmodsbuild refuses to run as root, and akmod-nvidia's %post would call
# it during install and fail the transaction - so install with scriptlets
# disabled, then drive the kmod build ourselves as the akmods user
useradd -r -d /var/cache/akmods -s /sbin/nologin akmods 2>/dev/null || true
mkdir -p /var/cache/akmods
chown -R akmods:akmods /var/cache/akmods
dnf5 install -y --setopt=tsflags=noscripts \
    "kernel-devel-${KVER}" \
    gcc make akmods rpm-build rpmdevtools \
    akmod-nvidia-470xx \
    xorg-x11-drv-nvidia-470xx \
    xorg-x11-drv-nvidia-470xx-cuda-libs \
    nvidia-container-toolkit \
    nvidia-persistenced

# Prebuild the kmod into the image for the image's own kernel (in a
# container build, uname -r is the host kernel, so pass it explicitly)
SRC=$(ls /usr/src/akmods/nvidia-470xx-kmod-*.src.rpm | head -1)
OUT=/var/cache/akmods/results
mkdir -p "$OUT" && chown akmods:akmods "$OUT"
runuser -s /bin/bash -c "/usr/sbin/akmodsbuild --quiet --kernels ${KVER} --outputdir ${OUT} ${SRC}" akmods
KMOD_RPM=$(find "$OUT" -name "kmod-nvidia-470xx-*${KVER}*.rpm" | head -1)
rpm -ivh --force --nosignature "${KMOD_RPM}"
depmod -a "${KVER}"

### Services

# Tailscale daemon (enrollment state persists in /var across image updates)
systemctl enable tailscaled

# Persistence daemon: keeps the GPU initialized, creates /dev/nvidia-uvm*
# nodes, and provides the socket the CDI spec mounts
systemctl enable nvidia-persistenced.service

# Belt and braces: make sure /dev/nvidia-uvm(-tools) exist for CDI even
# if persistenced is slow (devtmpfs doesn't create them; nvidia-modprobe
# is not shipped for the 470xx branch)
systemctl enable dominus-nvidia-uvm.service

# Drop any stale CDI spec carried over in /etc; nvidia-cdi-refresh.path
# regenerates it fresh at boot against the image's actual driver/libs
rm -f /etc/cdi/nvidia.yaml

# Regenerate the CDI spec (/etc/cdi/nvidia.yaml) when /dev/nvidia* appear
# (the kmod itself is prebuilt at image build time; /usr is read-only on
# bootc, so the akmods runtime service is deliberately not enabled)
systemctl enable nvidia-cdi-refresh.path

# Steamcmd bootstrap (post-deploy, checksum-verified)
systemctl enable dominus-steamcmd.service

# Console dashboard on tty1 (getty@tty1 is masked via system_files;
# login stays available on tty2+ and over SSH)
systemctl enable dominus-console.service
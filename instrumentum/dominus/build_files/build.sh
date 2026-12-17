#!/bin/bash
# ==============================================================================
# legion dominus - game server fleet host
#
# Minimal substrate for rootless quadlet game servers. Wine + 32-bit
# multilib for legacy server binaries. steamcmd is NOT baked here -
# it self-updates, so it installs post-deploy into /var (see
# dominus-steamcmd.service). No dev tooling, no third-party repos.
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

### Services

# Tailscale daemon (enrollment state persists in /var across image updates)
systemctl enable tailscaled

# Steamcmd bootstrap (post-deploy, checksum-verified)
systemctl enable dominus-steamcmd.service
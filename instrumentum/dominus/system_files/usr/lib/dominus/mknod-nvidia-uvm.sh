#!/bin/bash
# ==============================================================================
# Ensure /dev/nvidia-uvm and /dev/nvidia-uvm-tools exist for CDI device
# injection (nvidia.com/gpu=all stats these host nodes). The nvidia-uvm
# module registers under /proc/misc or the char-device table with a
# boot-dependent major/minor, and devtmpfs does not create the nodes
# (the 470xx branch ships no nvidia-modprobe). Retry briefly: the module
# may register slightly after this service starts.
# ==============================================================================
set -uo pipefail

for _ in $(seq 1 30); do
    [[ -e /dev/nvidia-uvm && -e /dev/nvidia-uvm-tools ]] && exit 0

    major="" minor=""
    line=$(grep -w nvidia-uvm /proc/misc 2>/dev/null) && { major=10; minor=${line%% *}; }
    if [[ -z "$major" ]]; then
        line=$(sed -n '/^Character devices/,/^$/p' /proc/devices 2>/dev/null | grep -w nvidia-uvm)
        [[ -n "$line" ]] && { major=${line%% *}; minor=0; }
    fi

    if [[ -n "$major" ]]; then
        [[ -e /dev/nvidia-uvm ]] || { mknod "/dev/nvidia-uvm" c "$major" "$minor" && chmod 666 /dev/nvidia-uvm; }
        [[ -e /dev/nvidia-uvm-tools ]] || { mknod "/dev/nvidia-uvm-tools" c "$major" "$((minor + 1))" && chmod 666 /dev/nvidia-uvm-tools; }
        [[ -e /dev/nvidia-uvm && -e /dev/nvidia-uvm-tools ]] && { echo "created /dev/nvidia-uvm{,-tools} at ${major}:${minor}"; exit 0; }
    fi

    modprobe nvidia-uvm 2>/dev/null || true
    sleep 1
done

echo "nvidia-uvm never registered; /dev/nvidia-uvm* missing" >&2
exit 1

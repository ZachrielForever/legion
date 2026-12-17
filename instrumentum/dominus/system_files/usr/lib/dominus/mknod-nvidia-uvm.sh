#!/bin/bash
# ==============================================================================
# Create /dev/nvidia-uvm from the misc-device minor registered by the
# nvidia-uvm module. devtmpfs does not create this node, and the 470xx
# branch ships no nvidia-modprobe - but CDI injection (nvidia.com/gpu=all)
# requires /dev/nvidia-uvm to exist on the host.
# ==============================================================================
set -euo pipefail

if [[ -e /dev/nvidia-uvm ]]; then
    exit 0
fi

minor=$(awk '$2 == "nvidia-uvm" {print $1}' /proc/misc)
if [[ -z "$minor" ]]; then
    echo "nvidia-uvm not registered in /proc/misc (module loaded?)" >&2
    exit 1
fi

mknod /dev/nvidia-uvm c 10 "$minor"
chmod 666 /dev/nvidia-uvm
echo "created /dev/nvidia-uvm c 10:${minor}"

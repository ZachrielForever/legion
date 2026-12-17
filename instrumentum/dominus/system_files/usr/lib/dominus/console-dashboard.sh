#!/bin/bash
# ==============================================================================
# legion dominus - console dashboard
#
# Lightweight hardware monitor shown on tty1 by dominus-console.service.
# Not a full btop: a compact status panel (CPU/GPU/mem/disk/net/services/
# game servers), refreshed every REFRESH seconds. Login is still available
# on tty2+ (Ctrl+Alt+F2) and over SSH.
# ==============================================================================

set -u

REFRESH=2
ESC=$'\033'

hide_cursor() { printf '%s[?25l' "$ESC"; }
show_cursor() { printf '%s[?25h' "$ESC"; }
clear()       { printf '%s[H%s[J' "$ESC" "$ESC"; }
on_exit()     { show_cursor; clear; exit 0; }
trap on_exit TERM INT
hide_cursor

# --- helpers -------------------------------------------------------------------

bar() { # bar <pct 0-100> <width>
    local pct=$1 width=$2 filled i
    (( pct < 0 )) && pct=0; (( pct > 100 )) && pct=100
    filled=$(( pct * width / 100 ))
    printf '['
    for (( i = 0; i < width; i++ )); do
        if (( i < filled )); then printf '#'; else printf '-'; fi
    done
    printf '] %3d%%' "$pct"
}

human() { # human <bytes>
    local b=$1
    if   (( b >= 1073741824 )); then printf '%.1fG' "$(awk -v b="$b" 'BEGIN{print b/1073741824}')"
    elif (( b >= 1048576 ));    then printf '%.1fM' "$(awk -v b="$b" 'BEGIN{print b/1048576}')"
    elif (( b >= 1024 ));       then printf '%.1fK' "$(awk -v b="$b" 'BEGIN{print b/1024}')"
    else printf '%dB' "$b"; fi
}

# cpu totals from /proc/stat (user nice system idle iowait irq softirq)
read_cpu() { awk '/^cpu / {print $2+$3+$4+$5+$6+$7+$8, $5+$6}' /proc/stat; }

cpu_temp() {
    local t zone v
    for zone in /sys/class/thermal/thermal_zone*/; do
        [[ -r "$zone/temp" && -r "$zone/type" ]] || continue
        t=$(cat "$zone/type" 2>/dev/null)
        case "$t" in *x86_pkg_temp*|*cpu*|*k10temp*|*coretemp*|*acpi*)
            v=$(awk '{print int($1/1000)}' "$zone/temp" 2>/dev/null)
            if [[ -n "$v" && "$v" -gt 0 ]]; then echo "${v}C"; return 0; fi
            ;;
        esac
    done
    if command -v sensors >/dev/null 2>&1; then
        v=$(sensors 2>/dev/null | awk -F'[+°]' '/Package id 0|Tctl|Tdie|Core 0/ {print $2; exit}')
        [[ -n "$v" ]] && { echo "${v}C"; return 0; }
    fi
    echo '?'
}

gpu_info() { # prints "driver: temp XC util N%" or "n/a"
    local card drv hwmon temp util
    for card in /sys/class/drm/card[0-9]*; do
        [[ -d "$card/device" ]] || continue
        drv=$(readlink "$card/device/driver" 2>/dev/null)
        case "$drv" in
            *nouveau*|*nvidia*) ;;
            *) continue ;;
        esac
        temp='?'
        for hwmon in "$card"/device/hwmon/hwmon*/; do
            [[ -r "$hwmon/temp1_input" ]] && temp=$(awk '{printf "%dC", $1/1000}' "$hwmon/temp1_input")
        done
        util='?'
        if command -v nvidia-smi >/dev/null 2>&1; then
            util=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null)
            [[ -n "$util" ]] && util="${util}%"
            if [[ "$temp" == "?" ]]; then
                t=$(nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader,nounits 2>/dev/null)
                [[ -n "$t" ]] && temp="${t}C"
            fi
        elif command -v nvidia-settings >/dev/null 2>&1; then
            t=$(nvidia-settings -q GPUCoreTemp -t 2>/dev/null); [[ -n "$t" ]] && temp="${t}C"
            u=$(nvidia-settings -q GPUUtilization -t 2>/dev/null); [[ -n "$u" ]] && util="${u}%"
        elif [[ -r "$card/device/gpu_busy_percent" ]]; then
            util="$(cat "$card/device/gpu_busy_percent")%"
        fi
        echo "${drv##*/}: temp ${temp} util ${util}"
        return 0
    done
    echo "n/a"
}

net_iface() {
    local d
    d=$(awk '/^default/ {print $5; exit}' /proc/net/route)
    if [[ -z "$d" ]]; then
        for d in /sys/class/net/*/; do
            d=${d%/}; d=${d##*/}
            [[ "$d" != "lo" && "$d" != tailscale0 ]] && { echo "$d"; return; }
        done
    fi
    echo "$d"
}

# --- state ---------------------------------------------------------------------

prev=$(read_cpu); prev_total=${prev% *}; prev_idle=${prev#* }
HOST=$(hostname)
OS=$(awk -F'"' '/^PRETTY_NAME/ {print $2}' /etc/os-release)
KERNEL=$(uname -r)
BOOTVER=$(sudo -n bootc status 2>/dev/null | awk '/version:/ {print $2; exit}')
IFACE=$(net_iface)

while true; do
    now=$(read_cpu); now_total=${now% *}; now_idle=${now#* }
    d_total=$(( now_total - prev_total )); d_idle=$(( now_idle - prev_idle ))
    prev_total=$now_total; prev_idle=$now_idle
    if (( d_total > 0 )); then cpu_pct=$(( (d_total - d_idle) * 100 / d_total )); else cpu_pct=0; fi

    load=$(cut -d' ' -f1-3 /proc/loadavg)
    up=$(awk '{printf "%dd %02dh %02dm", int($1/86400), int($1%86400/3600), int($1%3600/60)}' /proc/uptime)
    freq=$(awk '{printf "%.1fGHz", $1/1000000}' /sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq 2>/dev/null || echo '?')
    ctemp=$(cpu_temp)

    read -r mem_total mem_free mem_avail _ < <(awk '/^MemTotal/ {t=$2} /^MemAvailable/ {a=$2} END {print t, t-a, a}' /proc/meminfo)
    mem_pct=$(( (mem_total - mem_avail) * 100 / mem_total ))

    disk_root=$(df -h / | awk 'NR==2 {print $3"/"$2" ("$5")"}')
    disk_var=$(df -h /var | awk 'NR==2 {print $3"/"$2" ("$5")"}')

    rx=$(cat "/sys/class/net/${IFACE}/statistics/rx_bytes" 2>/dev/null || echo 0)
    tx=$(cat "/sys/class/net/${IFACE}/statistics/tx_bytes" 2>/dev/null || echo 0)
    ts_ip=$(ip -4 -brief addr show tailscale0 2>/dev/null | awk '{print $3}')
    [[ -z "$ts_ip" ]] && ts_ip="not joined"

    gpu=$(gpu_info)
    ts_state=$(systemctl is-active tailscaled 2>/dev/null)
    fw_state=$(systemctl is-active firewalld 2>/dev/null)
    sc_state=$([[ -x /var/lib/steamcmd/steamcmd.sh ]] && echo installed || echo missing)

    clear
    printf '%s' "${ESC}[1;36m"
    printf '  legion/dominus - console dashboard   %s   up %s\n' "$HOST" "$up"
    printf '%s' "${ESC}[0m"
    printf '  %s | kernel %s | boot %s\n\n' "$OS" "$KERNEL" "${BOOTVER:-unknown}"

    printf '  CPU   %s  %s  %s\n' "$(bar "$cpu_pct" 24)" "load $load" "${ctemp} @ $freq"
    printf '  MEM   %s  %dM / %dM\n' "$(bar "$mem_pct" 24)" "$(( (mem_total - mem_avail) / 1024 ))" "$(( mem_total / 1024 ))"
    printf '  GPU   GTX 1060: %s\n' "$gpu"
    printf '  DISK  / %s   /var %s\n' "$disk_root" "$disk_var"
    printf '  NET   %s %s | tailnet %s | rx %s tx %s\n\n' \
        "$IFACE" "$(ip -4 -brief addr show "$IFACE" 2>/dev/null | awk '{print $3}')" \
        "$ts_ip" "$(human "$rx")" "$(human "$tx")"

    failed=$(systemctl --failed --no-legend 2>/dev/null | grep -c . || true)
    printf '  services: tailscaled=%s firewalld=%s steamcmd=%s failed-units=%s\n\n' "$ts_state" "$fw_state" "$sc_state" "${failed:-0}"

    printf '  game servers:\n'
    pgrep -af -- '-dedicated' 2>/dev/null | head -4 | while read -r pid rest; do
        printf '    [%s] %s\n' "$pid" "$(echo "$rest" | cut -c1-60)"
    done
    ss -H -tuln 2>/dev/null | awk '{print $1, $5}' | grep -E ':(7777|7778|27015|27960|26000|10666|1234)' | head -6 | \
        while read -r proto addr; do printf '    listen %s %s\n' "$proto" "$addr"; done

    printf '\n  refresh %ss - login on tty2+ (Ctrl+Alt+F2) or SSH\n' "$REFRESH"
    sleep "$REFRESH"
done

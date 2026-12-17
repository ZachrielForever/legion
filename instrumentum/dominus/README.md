# Dominus — game server fleet host

Instrumentum-line node. Dedicated game servers and nothing else —
each server runs as a rootless quadlet container, the image itself
stays a minimal substrate.

## Lineage

Built directly from upstream `ucore:stable`, **not** from the legion
base image. Fleet policy (tailnet membership, SSH posture) is reapplied
by hand in `build_files/build.sh` — keep it in sync with
`build_files/build.sh` at the repo root when fleet policy changes.

## What's inside

- **Wine + 32-bit multilib** (`glibc.i686`) — Windows dedicated servers
  and ancient 32-bit Linux natives.
- **tmux** — attach-and-debug sessions on the console.
- **tailscale** (enabled) — the node joins the tailnet; enrollment
  state lives in `/var` and survives image updates.
- **steamcmd** — deliberately *not* baked in, it self-updates.
  `dominus-steamcmd.service` bootstraps a checksum-verified copy into
  `/var/lib/steamcmd` on first boot (idempotent; re-run after wiping
  `/var`).

No dev tooling, no third-party repos.

## Console (tty1)

The physical console is a dashboard, not a login prompt:
`dominus-console.service` runs `/usr/lib/dominus/console-dashboard.sh`
on tty1 — a lightweight hardware monitor (CPU/GPU/mem/disk/net, service
state, running dedicated servers and listening game ports), refreshed
every 2s. `getty@tty1` is masked, so login is on tty2+ (Ctrl+Alt+F2) or
SSH. The `console-login-helper-messages-gensnippet-ssh-keys` unit is
masked too, so SSH host keys are not printed on the physical screen.

The GTX 1060 (Pascal) is driven by **nouveau**: ucore ships a
`blacklist-nouveau.conf` meant for the proprietary-module nvidia
variants, which this image removes so the card gets native-resolution
KMS (1080p console instead of the 800x600 EFI framebuffer). Pascal is
not supported by nvidia-open; if CUDA/NVENC is ever needed, that means
the proprietary akmod path instead.

## Network posture

The `gameservers` firewalld zone is source-bound to the tailnet
(`100.64.0.0/10`) and opens the legacy server ports:

| Ports | Protocol | Typical use |
| ----- | -------- | ----------- |
| 7777-7788 | udp | Unreal/UT query+game |
| 27015-27960 | tcp | Source-engine (SRCDS) |
| 26000-28010 | udp | other legacy UDP servers |
| 10666 | udp | legacy query |
| 1234 | tcp+udp | legacy server |

SSH is keys-only, no root login, reachable from the tailnet only.
Game content and steamcmd state live in `/var`, never in the image.

## Planned

- Quadlet unit templates for the actual server workloads
- Per-game port additions to the `gameservers` zone as servers are stood up

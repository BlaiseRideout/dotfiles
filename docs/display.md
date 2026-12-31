# Display, GPU, and Login

## Desktop GPUs & Drivers

- **`nhuto`:** RTX 4080 (AD103) on CachyOS open NVIDIA driver (`linux-cachyos-nvidia-open`, plus an LTS kernel). No iGPU in use; `GBM_BACKEND=nvidia-drm`.
- **`oeuhnt`:** GTX 1080 on CachyOS.
- `nvidia-drm` rejects modes not in the monitor's EDID (custom modelines do not work; only EDID overrides can add modes). None are configured.
- `flatpak-nvidia-sync.timer` (`home/flatpak-nvidia-sync.nix`) keeps user Flatpak NVIDIA GL/GL32 runtimes in sync with `/sys/module/nvidia/version` so Flatpak apps don't silently fall back to `llvmpipe` after driver updates.

## Monitors (`nhuto`)

| Monitor | Mode | Position | Typical Connector |
|---|---|---|---|
| Samsung Odyssey G95C | 5120x1440 @ 239.761 Hz | 0,100 (primary) | DP-3 |
| AOC 24G15N | 1920x1080 @ 180 Hz, rotated right | 5120,0 | DP-2 |
| Samsung TV UN48JU6400 | 1080p60 | 6200,0 | HDMI-A-1 (off by default) |

- Always match by description in `hyprland.lua` (and make/model/serial in Sway's `kanshi/config`), not connector name.
- The G95C is a 10-bit HDR10 panel; 240 Hz requires DSC and two display pipelines, so the driver rejects 240 Hz if the TV is already lit. The TV therefore starts disabled and is enabled by `tv-autotoggle.sh` once reachable.

## Samsung TV Quirks

- 2015 model on **HDMI 3** ("HDMI 1/DVI" gave no picture).
- HDMI 1.4 EDID (300 MHz / 81 kHz max): 1440p60 is impossible and 4K50/60 is YCbCr 4:2:0 only (unsupported by `nvidia-drm`). Use `1080p60`.
- EDID serial encodes the HDMI input, so match make + model only.
- Reports "connected" with no EDID when powered off; power state is polled over the local network (`tv-autotoggle.sh`).
- No HDMI-CEC on NVIDIA Linux.

## Login

- `greetd` (VT 1) runs `noctalia-greeter-session` as `greeter`; `/usr/share/wayland-sessions` provides Hyprland and Sway.
- No X11 session; X apps run under Xwayland.

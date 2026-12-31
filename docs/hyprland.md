# Hyprland

Config: `~/.config/hypr/` (linked from `~/.dotfiles/.config/hypr`). Hyprland is configured in **Lua** (`hyprland.lua`), ported from the Sway config. Validate edits with:

```bash
Hyprland --verify-config -c ~/.config/hypr/hyprland.lua
```

## Files

- `hyprland.lua` — Monitors, workspaces, autostart, look, window rules, key bindings.
- `hypridle.conf` — Idle: lock at 10 min (`loginctl lock-session` -> `~/scripts/lock.sh` -> `hyprlock`), screens off (DPMS) at 15 min, desktops never suspend (laptop lid suspends).
- `hyprlock.conf` — Blurred, darkened screenshot per monitor; Esc / Ctrl+U clears password. Requires `/etc/pam.d/hyprlock`.
- `hyprpaper.conf` — Wallpaper rotation fallback where Noctalia isn't installed.
- `hyprtoolkit.conf` — Theme for hyprtoolkit apps (`hyprpolkitagent`, `hyprland-guiutils`).
- `xdph.conf` — Screen sharing (`max_fps = 30`). Portals: `~/.config/xdg-desktop-portal/hyprland-portals.conf` prefers `hyprland;gtk`.
- `clipboard.sh`, `run-launcher.sh`, `window-switcher.sh` — Fuzzel/fzf pickers.
- `~/.config/fuzzel/fuzzel.ini` — Fuzzel theme (Ubuntu font, matching window colours).

## Monitors and the TV

- `hl.monitor` rules match by `desc:` (make/model/serial), not connector name.
- On `nhuto`: Odyssey G95C `5120x1440@239.76` at `0x100`; AOC 24G15N `1920x1080@180` at `5120x0` (`transform = 3`, vertical); Samsung TV (`desc:Samsung Electric Company SAMSUNG `, make+model only) `1080p60` at `6200x0`, **disabled at startup**.
- `~/.config/sway/tv-autotoggle.sh` polls the TV's local network API (IP kept in `~/.config/agents/private.md` / the script) and calls `tv_set(true/false)` via `hyprctl eval`. It uses a lockfile and exits when its compositor exits.
- A TV that is off at login can appear as an HDMI port with no description at `1024x768` that never draws frames and hangs `grim`; `catch_blind_tv()` keeps it disabled until the TV answers.
- `hyprctl monitors all` lists disabled outputs too.

## Workspaces

- Ten workspaces (`$mod+1..0`), named with Font Awesome icon glyphs by `place_workspaces()` so Noctalia displays icons while numeric IDs/binds stay intact.
- Roles: primary (largest external) `1–8`, secondary `9`, tertiary (laptop panel, else TV) `10`. Missing roles fall through. Re-runs on `monitor.added`, `monitor.removed`, and `config.reloaded` with `keep_view`.
- Layouts: dwindle by default; `$mod+m` cycles dwindle -> master -> scrolling per workspace; `$mod+,` groups windows into tabs.
- **Lone windows on an ultrawide** are capped at 2:1 and centered by adding side gaps via `update_lone_windows()` (avoiding global `single_window_aspect_ratio`, which would also cap vertical monitors).

## Key Bindings (`$mod` = Super, Dvorak `h/t/n/s` = left/down/up/right)

- **Apps:** `Return` kitty; `CTRL+SHIFT+Escape` btop; `w` browser; `e` file manager (`xdg-open ~`, Nautilus); `k` KeePassXC; `q`/`x` close.
- **Shell/UI:** `d` Noctalia launcher; `minus` launcher windows provider; `Tab` Noctalia window switcher; `r` command runner (fuzzel); `v` Noctalia clipboard panel; `u` FSearch toggle; `SHIFT+q` session menu; `l` lock; `SHIFT+r` reload config.
- **Notifications:** `BackSpace` / `SHIFT+BackSpace` dismiss notifications (mako, else Noctalia).
- **Navigation:** `h/t/n/s` focus, `SHIFT+` move, `ALT+` resize, `CTRL+` and `CTRL+SHIFT+` step workspaces (wrapping `10 <-> 1`), `SHIFT+>`/`<` move workspace to right/left monitor.
- **Window state:** `f` fullscreen, `SHIFT+space` float, `CTRL+minus` toggle `scratchpad` special workspace.
- **Capture & screenshots:**
  - `Print` / `SHIFT+Print` / `CTRL+Print` — `grimblast` area / active window / output to `~/images/screenshots` + clipboard.
  - `SUPER+Print` — `~/scripts/capture.sh record` (region screen recording with system audio via `gpu-screen-recorder` HEVC to `~/videos/recordings`; press again to stop).
  - `SUPER+SHIFT+Print` — `~/scripts/capture.sh ocr` (region OCR via `grim` + `tesseract` to clipboard).
- Volume, brightness, and media keys use `pactl`, `brightnessctl`, and `playerctl`.

## Autostart (`hyprland.start`)

`ssh-agent.service`, import of `WAYLAND_DISPLAY` / `XDG_CURRENT_DESKTOP` / `XDG_SESSION_TYPE` / `HYPRLAND_INSTANCE_SIGNATURE` into systemd user env (unsetting stale `SWAYSOCK`/`I3SOCK`), `place_workspaces`, `xrdb -merge`, `noctalia` (or `hyprpaper` + `hyprpolkitagent` where Noctalia isn't installed), `hypridle`, `cliphist` watchers, `tv-autotoggle.sh`, `dex --autostart --environment Hyprland`, `udiskie --no-tray`, `selection-to-clipboard.sh`, and FSearch Flatpak (hidden).

## Scratchpad Apps

FSearch (Flatpak) and T3 Code stay running in special workspaces. Noctalia bar buttons call `~/.config/sway/scratchpad-app.sh APP toggle`; `$mod+u` toggles FSearch. Opening `special:t3code` pulls T3 Code onto the active workspace.

## Pitfalls

- Hyprland reaps child processes itself, so `os.execute` in Lua does not return exit status; use `succeeds()` (`io.popen`).
- `hyprctl eval '<lua>'` runs code in the config's Lua state (used by scripts for `tv_set()` and `place_workspaces()`).
- Config reload clears workspace rules (gaps, monitor placement), so `config.reloaded` reapplies them.
- Window events fire before layout settles; lone-window gap updates wait 50 ms.
- Login-launched apps inherit the `greetd` session environment; `environment.d` edits require re-login.

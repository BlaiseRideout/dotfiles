# Noctalia (Hyprland Shell)

CachyOS's `noctalia` package (started by `hyprland.lua`) provides the bar, launcher, clipboard panel, window switcher, notifications, session menu, and wallpapers. Styled to match the older Waybar look.

## Config Layers (later wins)

1. `~/.config/noctalia/config.toml` — CachyOS local defaults (not in repo).
2. `~/.config/noctalia/dotfiles.toml` — `[include]`s `~/.config/noctalia/dotfiles/*.toml` in name order, plus per-host `~/.config/noctalia/host.toml` (linked from `.config/noctalia/hosts/<host>.toml`). Lists (like `bar.default.end`) are replaced whole, not merged.
3. `~/.local/state/noctalia/settings.toml` — GUI changes. Loads last and overrides dotfiles until the entry is removed.

Files in `.config/noctalia/dotfiles/`:

- `bar.toml` — Bar sizing, opacity, styling, and shared widget lists. Per-host bar lists live in `.config/noctalia/hosts/<host>.toml`.
- `meters.toml` — Sysmon gauges (icon-only, values in tooltips) and plugin meters.
- `theme.toml` — Custom palette `Waybar` (`palettes/Waybar.json`, kitty's Japanesque) rather than wallpaper colours. Recolours btop, KDE schemes, Qt, and alacritty only (not kitty or GTK).
- `wallpaper.toml` — Random wallpaper per monitor every 15 min from `~/images/wallpapers/holo/{dualwide,vertical,wide}`, matched by monitor name substring (e.g. `G95C`, `24G15N`).

## Plugins & Tray Icons

- Plugins live in `~/.local/share/noctalia/plugins/` (linked by `home/noctalia.nix`, `home/llama-utils.nix`, and per-host modules): `bar-button`, `media`, `llama-meter` (server host), `zmk-battery` (desktops).
- `noctalia-flat-tray.service` (code in `~/.local/share/noctalia/tray-icons/`, needs `python-dbus` and `python-gobject`) republishes tray items (Discord, Dropbox) with flat white SVGs and forwards clicks/menus. Originals are hidden in `widget.tray.hidden`.
- `tailscale-systray.service` provides the Tailscale tray icon.
- `blueman` and `nm-applet` autostart entries are masked with `Hidden=true` in `home/noctalia.nix` because Noctalia provides native bluetooth and network widgets.

## Controlling Noctalia

- Panel toggles (used by Hyprland binds):
  - `noctalia msg panel-toggle launcher|clipboard|session`
  - `noctalia msg panel-toggle launcher /win`
  - `noctalia msg window-switcher`
  - `noctalia msg notification-clear-active`
- Restart: `pkill noctalia; hyprctl dispatch 'hl.dsp.exec_cmd("noctalia")'` (dispatchers take Lua expressions).
- Greeter: `greetd` runs `noctalia-greeter-session` (`/etc/greetd/config.toml`).

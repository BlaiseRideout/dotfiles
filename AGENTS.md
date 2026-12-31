# Dotfiles & Machine Setup Guide

Public repo (`BlaiseRideout/dotfiles`) at `~/.dotfiles`, linked into `~` and `~/.config` by Home Manager and provisioned by Ansible. Check live state before acting on these notes.

## Machines

| Config (`flake.nix`) | Role |
|---|---|
| `blaise@nhuto` | Primary CachyOS desktop (RTX 4080, Hyprland + Noctalia, local `llama-serve` server). |
| `blaise@oeuhnt` | Second CachyOS desktop (GTX 1080, Hyprland + Noctalia, ZFS pools in `/tank`, `~/ssd` for always-available data, `llama` client of `nhuto`). |
| `blaise@yoga-linux` | Lenovo Yoga Book 9i (CachyOS, Hyprland + Noctalia, `llama` client). Everything Yoga-specific lives in the `yoga/` submodule (`yoga/README.md`). |
| `laptop` | Dormant future work-laptop config (Hyprland + Noctalia, Sway fallback, no host module). Keep it building; don't delete it. |

A separate **private** repo manages the home server. Never put private hostnames, IPs, domains, accounts, drive serials, or secrets into `~/.dotfiles`. Put machine-local private pointers in `~/.config/agents/private.md` (untracked) and server notes in the private repo's own `AGENTS.md`.

## Main Gotchas

- **Hyprland config is Lua, not hyprlang.** Edit `~/.config/hypr/hyprland.lua` using `hl.*` APIs and validate with `Hyprland --verify-config -c ~/.config/hypr/hyprland.lua`. Helper apps (`hypridle`, `hyprlock`, `hyprpaper`, `hyprtoolkit`, `xdph`) still use `.conf` files.
- **Noctalia is the bar on Hyprland; Waybar is Sway-only.** Noctalia config layers: local CachyOS `~/.config/noctalia/config.toml` < `~/.config/noctalia/dotfiles.toml` (+ `dotfiles/*.toml` + `host.toml`) < GUI state `~/.local/state/noctalia/settings.toml` (wins over dotfiles until entries are removed).
- **Match monitors by description (make/model), not port.** On `nhuto`, the G95C's 240 Hz mode fails if the Samsung TV is lit at startup, so the TV starts disabled and `tv-autotoggle.sh` enables it once reachable.
- **Workspaces are placed by role, not monitor:** 1–8 primary (largest external), 9 secondary, 10 tertiary (laptop panel or TV). `place_workspaces()` reapplies this on monitor changes and reloads.
- **Out-of-store Home Manager symlinks:** Editing linked files takes effect immediately. Run `home-manager switch --flake ~/.dotfiles` only when a `.nix` file changes or a new script/file is added — and `git add` new files first or Nix won't see them.
- **Submodules:** `yoga/` and `vendor/llama-utils/` are git submodules read by `flake.nix` (`self.submodules = true`). Keep them initialized.
- **Committing:** Commit only when asked. Split commits by concern (stage individual hunks when needed). Blaise sometimes has uncommitted edits — mention them rather than silently including or excluding them. Never push unless asked.

## Keep Notes in Sync

**Same-commit rule:** Whenever a setup change alters machines, keybinds, services, scripts, package roles, or gotchas, update this file and/or the relevant `docs/*.md` **in the same commit** as the change.

## Reference Docs

Read the doc that matches the task:

- `docs/hyprland.md` — Lua config layout, monitors/TV, workspaces, keybinds (including `capture.sh`), autostart, scratchpads, pitfalls.
- `docs/noctalia.md` — Noctalia layers, bar/meters/plugins, `noctalia-flat-tray.service`, control commands.
- `docs/display.md` — GPU/driver, monitors, Samsung TV EDID/HDMI quirks, `greetd` login.
- `docs/dotfiles.md` — Repo layout, Home Manager modules, per-host configs (`nhuto`, `oeuhnt`, `yoga-linux`, `laptop`), Ansible roles & CLI-only mode.
- `docs/apps-and-services.md` — Theme/fonts, shell, apps, systemd user units, Google Drive bisync (`gdrive-sync` / `keepass-sync`), `oeuhnt` SSD backup, Sway fallback.
- `yoga/README.md` — Yoga Book 9i specifics.
- `vendor/llama-utils/AGENTS.md` & `vendor/llama-utils/README.md` — Local `llama.cpp` router, model table, `sbx-llama` sandboxes, and agent operational rules.

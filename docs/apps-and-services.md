# Apps, Theme, and Services

## Theme and Fonts

- **GTK 3/4:** `Orchis-Pink-Dark` theme, `Flatery-Pink-Dark` icons, `Bibata-Modern-Ice` cursor (24, set via `dconf` in `home/hyprland.nix`), dark preferred. `gtk-3.0/settings.ini` and `gtk-4.0/settings.ini` are linked in place; `gtk-4.0/gtk.css` imports Orchis for libadwaita apps; FSearch Flatpak gets its own stylesheet in `~/.var/app/io.github.cboxdoerfer.FSearch/config/gtk-3.0/gtk.css`.
- **Qt:** Kvantum `OrchisPinkDark` (`Kvantum/kvantum.kvconfig` + `environment.d/qt-theme.conf`).
- **Window colours** (pink focused border, deep pink title, cream text on dark grey) are shared by `hyprland.lua`, `fuzzel.ini`, `hyprtoolkit.conf`, CopyQ's theme, and Sway's `client.*` lines — keep them in sync.
- **Noctalia palette:** `Waybar` (kitty's Japanesque); kitty keeps its own colours.
- **Fonts:** Ubuntu (fuzzel/hypr), Adwaita Sans (GTK), Font Awesome 6 and MesloLGS NF (Home Manager).

## Shell, Terminal, and Apps

- **Shell:** zsh + Oh My Zsh + `zsh-autosuggestions` + `zsh-syntax-highlighting` (from Nix) + Powerline prompt; fzf (`Ctrl-R` history, `Ctrl-Y` file picker); 100k shared history (leading space skips history).
- **Terminal & editor:** kitty (`Shift+Insert` pastes clipboard), tmux with powerline, Neovim.
- **Default apps:** Nautilus (`inode/directory`), qView (image viewer, set by Ansible).
- **Scratchpad apps:** FSearch (Flatpak) and T3 Code (`~/.local/bin/t3code`; `com.t3tools.*.png` is gitignored because it rewrites tray icon timestamps on launch).
- **Other apps:** KeePassXC, Dropbox, CopyQ (kept running alongside `cliphist`), Spotify, Discord, VS Code, GIMP, Audacity, OpenRGB (Flatpak), Clip Studio Paint (Wine/Bottles, opt-in `csp` role).
- **Screen capture:** `grimblast` (Hyprland) / `grimshot` (Sway) to `~/images/screenshots`; `scripts/capture.sh` (`gpu-screen-recorder` HEVC to `~/videos/recordings`, `tesseract` OCR to clipboard).

## Systemd User Units

- `ssh-agent.service` — Shared agent at `$XDG_RUNTIME_DIR/ssh-agent.socket`.
- `fsearch-update.timer` — Daily FSearch index update (`fsearch -u`).
- `noctalia-flat-tray.service` & `tailscale-systray.service` — Noctalia tray integration (`home/noctalia.nix`).
- `llama-serve.service` — Local `llama.cpp` router on `127.0.0.1:9931` (`nhuto` only, `home/llama-utils.nix`).
- `llama-tokens.timer` — Adds up the router's token counts from its log every minute (`nhuto` only, `home/llama-utils.nix`); `llama-tokens` shows them per day and model.
- `holo-wallpapers.{path,timer}` — Crops new wallpapers in `~/images/wallpapers/holo/wide` into `dualwide`/`ultrawide`/`vertical` using `llama-serve` + waifu2x (`home/holo-wallpapers.nix`).
- `flatpak-nvidia-sync.timer` — Matches user Flatpak NVIDIA GL runtimes to host driver version (`home/flatpak-nvidia-sync.nix`).
- `gdrive-sync@<path>.timer` & `gdrive-sync-watch@<path>.service` — Two-way Google Drive sync (`home/gdrive-sync.nix`).
- `ssd-backup-inkwire.timer` — Daily backup of `~/ssd/inkwire` to the ZFS pool on `oeuhnt` (`home/hosts/oeuhnt.nix`).

## Google Drive Sync (`rclone bisync`)

- Configured per host via `gdrive-sync.paths` in `home/hosts/<host>.nix` (module `home/gdrive-sync.nix`).
- Uses personal OAuth remote `gdrive` in `~/.config/rclone/rclone.conf` (untracked) and shared filter `~/.config/rclone/gdrive-bisync.filter`.
- Runs every 10 min via timer plus on local changes via `inotifywait` (`watchQuiet = 120` for render/download folders; `dataset = "tank/..."` on `oeuhnt` so locked ZFS pools skip cleanly).
- KeePass (`documents/keepass`) uses `scripts/keepass-sync` instead of generic bisync (syncs `passwords.kdbx` with the Drive root file used by Keepass2Android).
- Manual dry run: `~/scripts/gdrive-sync images/wallpapers --dry-run`. Logs: `journalctl --user -u 'gdrive-sync@*'`.
- Keep `~/images/wallpapers/holo/{wide,dualwide,vertical}` intact (used by Noctalia, hyprpaper, and Sway).

## Sway (Fallback Session Only)

Sway is kept working as a fallback session; Hyprland is the daily driver everywhere.

- Config: `~/.config/sway/config` + helpers (`swayworkspace.sh`, `center_single.py`, `autotiling.py`, `equalize_split.py`, `sway_scratchpad.sh`, plus `selection-to-clipboard.sh`, `tv-autotoggle.sh`, `scratchpad-app.sh` shared with Hyprland).
- Bar: self-built Waybar (`~/.config/waybar`, `launch.sh`); `custom/makomode` uses `scripts/dndctl.sh`.
- Monitor profiles: `~/.config/kanshi/config` + `move_workspaces.sh` (`DRY_RUN=1` accepts `swaymsg -t get_outputs -r` JSON on stdin).
- Pitfalls: `swaymsg` can report success on failed output changes (verify with `swaymsg -t get_outputs`); use `swaymsg -- ...` for flag-like args; quote `exec` commands containing `;`.

# Dotfiles, Home Manager, and Ansible

## Repo Layout

- `flake.nix` — Home Manager configurations (`<user>@<hostname>`):
  - `blaise@nhuto` — Primary desktop (RTX 4080): `common` + `sway` + `hyprland` + `hosts/nhuto` (`noctalia`, `llama-utils` server, `gdrive-sync`, `holo-wallpapers`, `flatpak-nvidia-sync`, ZMK battery plugin).
  - `blaise@oeuhnt` — Second desktop (GTX 1080): same base as `nhuto`, `llama-utils` client, ZFS-aware `gdrive-sync` (`dataset = "tank/..."`), `ssd-backup-inkwire` timer, and `keepass-sync` against `~/ssd/keepass/passwords.kdbx`.
  - `blaise@yoga-linux` — Yoga Book 9i: `common` + `sway` + `hyprland` + `noctalia` + `hosts/yoga-linux` (`yoga/nix/module.nix`, `csp`, `llama-utils` client, `gdrive-sync` for wallpapers + KeePass).
  - `laptop` — Dormant future work-laptop config (`common` + `sway` + `hyprland` + `noctalia`, no host module). Keep it building:
    ```bash
    nix build --no-link ~/.dotfiles#homeConfigurations.laptop.activationPackage
    ```
- `home/common.nix` — Shared across every Home Manager machine: shells, editors, tmux, powerline, `.ssh/{config,authorized_keys}` (with `sshStrictModes` activation hook), `~/scripts/*`, GTK/Kvantum theme files, `environment.d`, `ssh-agent.service`, `fsearch-update.timer`, and global agent instruction links (`~/.claude/CLAUDE.md`, `~/.gemini/config/GEMINI.md`, `~/.gemini/GEMINI.md` -> `agent/global.md`).
- `home/lib.nix` — `dotfiles.configDirs`, `dotfiles.homeFiles`, and `dotfilesLink` (`mkOutOfStoreSymlink` into `~/.dotfiles`).
- `home/sway.nix`, `home/hyprland.nix`, `home/noctalia.nix`, `home/openbox.nix`, `home/zoom.nix`, `home/csp.nix` — Desktop/app modules.
- `home/gdrive-sync.nix`, `home/llama-utils.nix`, `home/holo-wallpapers.nix`, `home/flatpak-nvidia-sync.nix` — Service modules.
- `build/` — Self-built Waybar (pacman) and patched `nwg-dock` (desktops + Yoga).
- `csp/` — Clip Studio Paint under Wine/Bottles (`home/csp.nix` + Ansible `csp` role).
- `vendor/llama-utils/` and `yoga/` — Git submodules (`self.submodules = true` in `flake.nix`; clone with `--recursive` or run `git submodule update --init`).
- `ansible/setup.yaml` — Single playbook for every machine:
  - Defaults to CLI-only (`roles/cli`, no Nix; Ansible links files directly and backs up collisions as `NAME.before-dotfiles`). Supports apt, pacman, and Termux (`ANSIBLE_CONFIG=termux.cfg`).
  - Known desktops (`desktop_hosts: [nhuto, oeuhnt, yoga-linux]` in `ansible/group_vars/computers/main.yaml`) get `ansible/tasks/desktop.yaml` (packages, Nix + Home Manager, themes, Waybar/nwg-dock builds, Noctalia, session/PAM/keyring, Tailscale, gaming on desktops, `llama` on `nhuto`, `yoga` on `yoga-linux`).
  - Useful overrides: `-e desktop=sway`, `-e apps=false`, `-e noctalia=false`, `-e hyprland=false`, `-e llama_update=true`, `-e csp_enable=true`, `-e hm_fast=true`.

## Applying Changes

- Linked files edit in place (Hyprland reloads on save; Noctalia re-reads config).
- After editing `.nix` files or adding new tracked files:
  ```bash
  git add <new-files>
  home-manager switch --flake ~/.dotfiles
  ```
- System setup:
  ```bash
  cd ~/.dotfiles/ansible && ansible-playbook setup.yaml
  ```
  (Asks for sudo once; safe to re-run; upgrades pacman packages on CachyOS.)

## Per-Machine Storage & Conventions

- **`nhuto`:** Home folders (`~/images`, etc.) are symlinks into `/mnt/files`.
- **`oeuhnt`:** `~/audio`, `~/documents`, `~/images`, `~/prog`, and `~/videos` link into encrypted ZFS pools under `/tank` (locked at boot). Always-needed items (`wallpapers`, `keepass`, `inkwire`, and private repos) stay on the system SSD in `~/ssd`. `gdrive-sync` uses `dataset = "tank/..."` (`scripts/on-dataset`) so syncs pause cleanly while pools are locked.
- Shared configs key off hardware descriptions, never port numbers (`HDMI-A-1` can be a normal monitor on a laptop).
- `kanshi/config` is Sway-only and edited directly by Blaise — re-read before changing it.

## Committing

- Commit only when asked; split by concern; never push unless asked.
- Mention any pre-existing uncommitted edits rather than silently including or excluding them.
- Update `AGENTS.md` / `docs/*.md` in the same commit whenever setup behavior changes.

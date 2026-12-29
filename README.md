dotfiles
========

Dotfiles and scripts I use, linked into place by [Home Manager](https://github.com/nix-community/home-manager).

One playbook sets up every machine. By default it does the command line only: zsh, bash, tmux,
Neovim, powerline and their tools. The desktops it knows by name (nhuto, oeuhnt, yoga-linux) get everything.

    sudo apt install ansible git       # Debian / Ubuntu / Mint
    sudo pacman -S ansible git         # CachyOS / Arch
    git clone --recursive https://github.com/BlaiseRideout/dotfiles.git ~/.dotfiles
    cd ~/.dotfiles/ansible
    ansible-playbook setup.yaml                      # what this machine is known for, else command line only
    ansible-playbook setup.yaml -e desktop=sway      # a new desktop: Hyprland + Noctalia, Sway as the fallback (apt: Sway only)
    ansible-playbook setup.yaml -e desktop=openbox   # Openbox + tint2
    ansible-playbook setup.yaml -e hyprland=false    # on a desktop: Sway only
    ansible-playbook setup.yaml -e apps=false        # on a desktop: skip the apps (GIMP, Spotify, VS Code, ...)

To make a new machine a desktop for good, add its name to `desktop_hosts` in
`ansible/group_vars/computers/main.yaml`.

Termux:

    pkg upgrade && pkg install git python python-cryptography && pip install ansible-core
    git clone https://github.com/BlaiseRideout/dotfiles.git ~/.dotfiles
    cd ~/.dotfiles/ansible
    ANSIBLE_CONFIG=termux.cfg ansible-playbook setup.yaml

Then close Termux completely and open it again, for zsh and the font.

Command line only means no Nix: Ansible links the settings itself, and files that are in the way are kept
as `NAME.before-dotfiles`. On desktops it installs the distro's packages (apt or pacman, whichever is
there), Nix and the Home Manager config for this machine (`<user>@<hostname>` in `flake.nix`, else its
generic `laptop` config, or `-e hm_config=<name>`).

Layout:

- `flake.nix`: one Home Manager config per machine
- `home/common.nix`: every machine (shell, vim/nvim, tmux, powerline, ssh, scripts)
- `home/sway.nix`, `home/hyprland.nix`, `home/openbox.nix`: per desktop
- `home/hosts/<hostname>.nix`: per machine
- `build/`: the self-built Waybar (pacman) and nwg-dock
- `ansible/setup.yaml`: system setup. `ansible/roles/cli` is the command line; `ansible/tasks/desktop.yaml`
  lists the roles of a desktop, in order; `ansible/group_vars` has the settings and package lists
- `csp/`: Clip Studio Paint under Wine (Bottles), `home/csp.nix` and the `csp` role

Linked files point into this checkout, so edits take effect without a rebuild.
After changing a `.nix` file: `home-manager switch --flake ~/.dotfiles`
(new files must be `git add`ed first, or Nix won't see them).

On CachyOS / Arch, Ansible also installs Noctalia and the Python dependencies
for its flat tray icons. The tray service starts in an active graphical session,
or on the next graphical login. Use `-e noctalia=false` to skip this setup.
The shared SSH agent starts after Home Manager links its unit.

On the Yoga, run `build/nwg-dock/build.sh` once to install the patched dock
for the next Hyprland login. The build uses the host's GTK4 and gtk4-layer-shell.
Until the build is installed, the Yoga uses its Noctalia dock.

Zsh uses Oh My Zsh with the existing Powerline prompt. Home Manager supplies
Oh My Zsh, zsh-autosuggestions and zsh-syntax-highlighting; `.zshrc` stays editable.

- Gray suggestions come from history, then completion: Right/End accepts them;
  Alt-Right accepts a word.
- Type part of a command and press Up/Down (or Ctrl-P/Ctrl-N) to search history.
- Ctrl-R opens fzf history search; Ctrl-Y opens the existing file picker.
- Tab offers grouped, case-insensitive completion; commands are highlighted as you type.
- History keeps 100,000 entries shared across shells. Start a command with a space
  to leave it out of saved history.

Two parts live in their own repositories, as submodules:

- `vendor/llama-utils`: the llama tools, [llama-utils](https://github.com/BlaiseRideout/llama-utils).
- `yoga`: everything specific to the Lenovo Yoga Book 9i (scripts, Hyprland module,
  Home Manager module, system playbook, write-ups),
  [Yoga-Book-9i-Hyprland](https://github.com/BlaiseRideout/Yoga-Book-9i-Hyprland).

Clone with `--recursive`, or run `git submodule update --init` after cloning: the
flake reads submodules (`self.submodules`), so `home-manager switch` needs them checked out.

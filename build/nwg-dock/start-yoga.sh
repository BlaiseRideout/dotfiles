#!/usr/bin/env bash
# Hyprland's Yoga login starts Noctalia and, when installed, the patched dock.
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
dock="$HOME/.local/bin/nwg-dock"
control="${XDG_RUNTIME_DIR:?}/yoga/nwg-dock"
data_home="${XDG_DATA_HOME:-$HOME/.local/share}"
override="${XDG_CONFIG_HOME:-$HOME/.config}/noctalia/zz-dotfiles-yoga-nwg-dock.toml"
source="$here/yoga-noctalia.toml"

owns_override() {
    [[ -L "$override" && $(readlink -- "$override") == "$source" ]]
}

if [[ ! -x "$dock" || ! -f "$data_home/nwg-dock-hyprland/session-control" ]]; then
    if owns_override; then unlink "$override"; fi
    exec noctalia
fi

mkdir -p -- "$control" "${override%/*}"
exec 9>"$control/start.lock"
flock -n 9 || exit 0
if ! owns_override && ! ln -s -- "$source" "$override"; then
    exec noctalia
fi

dock_pid=
reveal_pid=
cleanup() {
    if [[ -n "$reveal_pid" ]]; then
        kill "$reveal_pid" 2>/dev/null || true
    fi
    if [[ -n "$dock_pid" ]]; then
        kill "$dock_pid" 2>/dev/null || true
    fi
    if [[ -f "$control/pid" ]]; then unlink "$control/pid"; fi
    if owns_override; then unlink "$override"; fi
    noctalia msg config-reload >/dev/null 2>&1 || true
}
trap cleanup EXIT
trap 'exit 0' HUP INT TERM

noctalia 9>&- &
# Visible whenever the focused screen's workspace is empty, as on the desktops.
NWG_DOCK_CONTROL_DIR="$control" "$here/../../.config/hypr/dock-empty-reveal.py" 9>&- &
reveal_pid=$!
NWG_DOCK_CONTROL_DIR="$control" "$dock" -d -i 48 --mb 0 --hide-timeout 400 --launch-animation \
    -s "$here/../../.config/nwg-dock-hyprland/style.css" 9>&- &
dock_pid=$!
printf '%s\n' "$dock_pid" > "$control/pid"
status=0
wait "$dock_pid" || status=$?
dock_pid=
exit "$status"

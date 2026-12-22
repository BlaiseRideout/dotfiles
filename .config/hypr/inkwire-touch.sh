#!/usr/bin/env bash
# Touch-gesture plugin (hyprgrass) control for Inkwire's tablet touchscreen at the desk.
# The gestures themselves: inkwire-touch.lua, next to this file. Modelled on the Yoga's
# yoga/bin/yoga-touch.
#
#   inkwire-touch.sh load      # login only (inkwire-touch.lua's hyprland.start hook)
#   inkwire-touch.sh enable    # lift the switch; the gestures come back at the next login
#   inkwire-touch.sh disable   # set the switch: no plugin at any login
#   inkwire-touch.sh recover   # the rescue (SUPER+CTRL+SHIFT+Escape): switch off, unload, reload
#   inkwire-touch.sh status
#
# Loading a plugin into a session that's been running a while went badly on 2026-12-15:
# `hyprpm enable hyprgrass` at 10:39 made Hyprland reload its config with a (frozen) Inkwire
# session up, an output dropped and came back, and every client died with Wayland protocol
# errors (Noctalia, the portals, the Claude app). So the plugin is only loaded at login,
# within LOAD_WINDOW seconds of Hyprland starting, before the apps and any Inkwire session.
# Never run `hyprpm enable`/`hyprpm reload` in a live session for this.
#
# Guards, as on the Yoga:
#   - the switch: $STATE/plugins.off -> `load` does nothing (recover/disable set it).
#   - the crash guard: `load` writes $STATE/loading, removed 20 s later if Hyprland is up. If a
#     Hyprland crash report is newer than a leftover marker, the next `load` switches off.
#   - one copy: an unloaded hyprgrass stays mapped in Hyprland, and loading one next to it
#     crashed Hyprland on the Yoga (2026-11-12), so `load` refuses if any is mapped.
set -u

state=${XDG_STATE_HOME:-$HOME/.local/state}/inkwire-touch
off=$state/plugins.off loading=$state/loading
rt=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
LOAD_WINDOW=120

say() { echo "inkwire-touch: $*" >&2; }
note() {
  command -v notify-send >/dev/null && notify-send -a inkwire-touch "$1" "${2:-}" 2>/dev/null
  say "$1${2:+: $2}"
}
find_instance() {
  if [ -n "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && [ -d "$rt/hypr/$HYPRLAND_INSTANCE_SIGNATURE" ]; then
    return 0
  fi
  local d pid
  for d in $(ls -dt "$rt"/hypr/*/ 2>/dev/null); do
    pid=$(head -1 "$d/hyprland.lock" 2>/dev/null)
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      HYPRLAND_INSTANCE_SIGNATURE=$(basename "$d"); export HYPRLAND_INSTANCE_SIGNATURE
      return 0
    fi
  done
  return 1
}
hypr_pid() { head -1 "$rt/hypr/$HYPRLAND_INSTANCE_SIGNATURE/hyprland.lock" 2>/dev/null; }
hypr_age() { ps -o etimes= -p "$(hypr_pid)" 2>/dev/null | tr -d ' '; }
mapped_hyprgrass() { grep -s -o '/[^ ]*hyprgrass[^ ]*\.so$' "/proc/$(hypr_pid)/maps" | sort -u; }

load() {
  [ -e "$off" ] && { say "switched off ($off); 'inkwire-touch.sh enable' lifts it"; return 0; }
  mkdir -p "$state"
  if [ -e "$loading" ]; then
    if [ -n "$(find "${XDG_CACHE_HOME:-$HOME/.cache}/hyprland" -maxdepth 1 -name 'hyprlandCrashReport*.txt' -newer "$loading" 2>/dev/null | head -n1)" ]; then
      : > "$off"; rm -f "$loading"
      note "Touch gestures switched off" "Hyprland crashed within 20 s of loading them last time. 'inkwire-touch.sh enable' turns them back on at the next login."
      return 0
    fi
    rm -f "$loading"
  fi
  find_instance || { say "no running Hyprland"; return 1; }
  # wait for the compositor to answer (the start hook runs while it is still starting up)
  local i
  for i in $(seq 1 20); do hyprctl -j monitors >/dev/null 2>&1 && break; sleep 0.5; done
  if hyprctl plugin list 2>/dev/null | grep -q '^Plugin hyprgrass '; then say "already loaded"; return 0; fi
  local age; age=$(hypr_age)
  if [ -z "${INKWIRE_TOUCH_FORCE:-}" ] && [ "${age:-0}" -gt "$LOAD_WINDOW" ]; then
    note "Touch gestures not loaded" "Hyprland has been running for ${age}s; the plugin only loads at login. Log out and in."
    return 0
  fi
  if [ -n "$(mapped_hyprgrass)" ]; then
    note "Touch gestures not loaded" "an unloaded copy is still mapped in this Hyprland; log out and in."
    return 0
  fi
  command -v hyprpm >/dev/null || { say "hyprpm is not installed"; return 1; }
  date +%s > "$loading"
  ( sleep 20; hyprctl version >/dev/null 2>&1 && rm -f "$loading" ) >/dev/null 2>&1 &
  disown
  local out rc
  out=$(hyprpm reload -n 2>&1); rc=$?
  if [ $rc -ne 0 ] || ! hyprctl plugin list 2>/dev/null | grep -q '^Plugin hyprgrass '; then
    note "Touch gestures not loaded" "hyprpm reload failed (after a Hyprland update run 'hyprpm update' in a terminal, then log out and in): $(echo "$out" | tail -n 2 | tr '\n' ' ')"
    return 1
  fi
  say "hyprgrass loaded"
}

recover() {
  mkdir -p "$state"; : > "$off"; rm -f "$loading"
  if find_instance; then
    local so
    for so in /var/cache/hyprpm/"$USER"/*/*.so; do
      [ -e "$so" ] && hyprctl plugin unload "$so" >/dev/null 2>&1
    done
    hyprctl reload >/dev/null 2>&1
  fi
  note "Touch gestures off" "plugin unloaded and kept off. 'inkwire-touch.sh enable' (in a terminal) brings it back at the next login."
}

case "${1:-}" in
  load) load ;;
  enable)
    rm -f "$off" "$loading"
    note "Touch gestures on" "they load at the next login (log out and in); never with hyprpm in a running session" ;;
  disable) mkdir -p "$state"; : > "$off"; say "switched off: no plugin at the next login" ;;
  recover) recover ;;
  status)
    [ -e "$off" ] && echo "switch: OFF ($off)" || echo "switch: on (loads at login)"
    [ -e "$loading" ] && echo "crash guard: loading marker present" || echo "crash guard: clear"
    if find_instance; then
      echo "hyprland: up $(hypr_age)s"; hyprctl plugin list
      m=$(mapped_hyprgrass); if [ -n "$m" ]; then echo "mapped: $m"; fi
    else echo "hyprland: not running"; fi ;;
  *) sed -n '2,/^set -u/p' "$0" | sed '$d;s/^# \{0,1\}//' >&2; exit 2 ;;
esac

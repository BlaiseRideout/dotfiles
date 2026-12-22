#!/bin/bash

NUM_OPS=8
ALL_OPS=15

corrupt_image () {
  IMAGE_PATH="$1"
  OP="$2"

  case $OP in
    0) echo "minimum"; mogrify -statistic minimum 10 $IMAGE_PATH ;;
    1) echo "maximum"; mogrify -statistic maximum 10 $IMAGE_PATH ;;
    2) echo "sample"; mogrify -sample 10% -sample 1000% $IMAGE_PATH ;;
    3) echo "scale"; mogrify -scale 10% -scale 1000% $IMAGE_PATH ;;
    4) echo "rms"; mogrify -statistic rms 10 $IMAGE_PATH ;;
    5) echo "standarddeviation"; mogrify -statistic standarddeviation 10 $IMAGE_PATH ;;
    6) echo "gradient"; mogrify -statistic gradient 10 $IMAGE_PATH ;;
    7) echo "mean"; mogrify -statistic mean 10 $IMAGE_PATH ;;

    # Slower ops
    8) echo "resize"; mogrify -resize 10% -resize 1000% $IMAGE_PATH ;;
    9) echo "spread"; mogrify -spread 10 $IMAGE_PATH ;;
    10) echo "median"; mogrify -statistic median 10 $IMAGE_PATH ;;
    11) echo "mode"; mogrify -statistic mode 10 $IMAGE_PATH ;;
    12) echo "nonpeak"; mogrify -statistic nonpeak 10 $IMAGE_PATH ;;
    13) echo "blur"; mogrify -blur 5x5 $IMAGE_PATH ;;
    14) echo "paint"; mogrify -paint 3 $IMAGE_PATH ;;
  esac
}

if [[ "$1" == "bench" ]]; then
  echo "Benchmark:"
  export TIMEFORMAT='%R'
  for OP in $(seq 0 $(( $ALL_OPS-1 ))); do
    echo $OPERATION
    # UNIX timestamp concatenated with nanoseconds
    T="$(date +%s%N)"

    for OUTPUT in `swaymsg -t get_outputs | jq -r '.[] | select(.active == true) | .name'`
    do
      IMAGE=/tmp/$OUTPUT-lock.png
      grim -o $OUTPUT $IMAGE

      corrupt_image $IMAGE $OP
    done

    # Time interval in nanoseconds
    T="$(($(date +%s%N)-T))"
    # Milliseconds
    M="$((T/1000000))"
    echo "Time in millis: ${M}"
  done
  exit
fi

OPERATION=$((RANDOM % $NUM_OPS))

# Active outputs, under Sway or Hyprland
outputs() {
  if [[ -n $HYPRLAND_INSTANCE_SIGNATURE ]]; then
    hyprctl monitors -j | jq -r '.[].name'
  else
    swaymsg -t get_outputs | jq -r '.[] | select(.active == true) | .name'
  fi
}

# Hyprland: hyprlock (~/.config/hypr/hyprlock.conf), the distro's with its own PAM
# service; swaylock below where it isn't installed.
hyprlock_ready() {
  command -v hyprlock >/dev/null
}
is_yoga_book() {
  [[ $(< /sys/class/dmi/id/product_version) == *"Yoga Book 9"* ]] 2>/dev/null
}
# Yoga Book 9i, two things hyprlock does not do right by itself. Yoga only (the check is the DMI
# product version); everything else gets the per-output captures below.
#  1. Its `path = screenshot` background comes out upside down on the top panel (mounted
#     rotated 180 degrees, Hyprland transform 2): hyprlock does not undo the screencopy
#     transform, so the blurred workspace behind the password box was flipped, and flashed
#     flipped again as the lock faded out. grim captures in the logical (upright)
#     orientation, so for each rotated panel capture it here and give hyprlock that image for
#     the monitor, via one extra `background` per panel right after the stock one (the stock
#     screenshot is then covered).
#  2. The password box is drawn on every monitor. While the top panel is lit it is the one you
#     look at, and a second box on the bottom panel (under the on-screen keyboard or the
#     docked keyboard) is only in the way: with both laptop panels on, the box is drawn on
#     every monitor except the bottom panel. With only one lit, or none of the laptop panels
#     on (docked to external monitors), the stock config is untouched in this respect.
# Both work on a copy of hyprlock.conf in ~/.cache/hyprlock. Prints the config to use (or
# nothing: use the stock one).
yoga_lock_conf() {
  is_yoga_book || return 0
  command -v jq >/dev/null || return 0
  local dir=${XDG_CACHE_HOME:-$HOME/.cache}/hyprlock src=$HOME/.config/hypr/hyprlock.conf
  local conf=$dir/hyprlock.conf extra="" out png top bottom fields="" mons
  [[ -r $src ]] || return 0
  mkdir -p "$dir" || return 0
  mons=$(hyprctl monitors -j) || return 0
  if command -v grim >/dev/null; then
    while read -r out; do
      png=$dir/$out.png
      grim -o "$out" "$png" 2>/dev/null || continue
      extra+=$'\n'"background {
    monitor = $out
    path = $png
    blur_passes = 3
    blur_size = 8
    noise = 0.02
    brightness = 0.6
}"$'\n'
    done < <(jq -r '.[] | select(.transform != 0 and (.description | test("Samsung Display Corp"))) | .name' <<<"$mons")
  fi
  # the panels' output names, top first (yoga/hypr/yoga.lua)
  if panels=$(hyprctl repl 'return table.concat({yoga_panel_outputs()}, ",")' 2>/dev/null) \
      && [[ $panels =~ ^([^,\ ]+),([^,\ ]+)$ ]]; then
    top=${BASH_REMATCH[1]} bottom=${BASH_REMATCH[2]}
    if [[ $(jq -r --arg a "$top" --arg b "$bottom" \
        '[.[] | select((.name == $a or .name == $b) and (.disabled | not))] | length' <<<"$mons") == 2 ]]; then
      fields=$(jq -r --arg b "$bottom" '.[] | select(.disabled | not) | select(.name != $b) | .name' <<<"$mons" | tr '\n' ' ')
    fi
  fi
  [[ -n $extra || -n $fields ]] || return 0
  awk -v extra="$extra" -v fields="$fields" '
    BEGIN { n = split(fields, names, " ") }
    /^input-field[ ]*\{/ && n > 0 { infield = 1; blk = "" }
    infield { blk = blk $0 "\n"; if ($0 ~ /^\}/) {
        infield = 0
        for (i = 1; i <= n; i++) { b = blk; sub(/monitor =[^\n]*/, "monitor = " names[i], b); printf "%s", b }
      }
      next }
    {print}
    /^background[ ]*\{/ {inbg=1}
    inbg && /^\}/ && !done {print extra; done=1; inbg=0}
  ' "$src" > "$conf.tmp" && mv "$conf.tmp" "$conf" && echo "$conf"
}

if [[ $1 == "--yoga-lock-conf" ]]; then yoga_lock_conf; exit 0; fi

if [[ -n $HYPRLAND_INSTANCE_SIGNATURE ]] && hyprlock_ready; then
  # Move into a systemd scope of our own, out of whatever cgroup called us. A lock started from a
  # shell inside a cgroup that later ends (a Claude/T3 Code agent's scope: "lock the PC when
  # you're done") was killed with it, SIGTERM to hyprlock and lock.sh together, and Hyprland
  # showed its "lockscreen crashed" splash (2026-11-09 01:38). `&`, setsid and nohup do not help:
  # they leave the cgroup alone. --scope moves this very process and execs the script again, so
  # the environment is kept and the call still blocks until the unlock (hypridle's
  # before_sleep_cmd relies on that).
  if [[ -z ${LOCK_SH_DETACHED:-} ]] && command -v systemd-run >/dev/null; then
    LOCK_SH_DETACHED=1 exec systemd-run --user --scope --quiet --collect \
      --description="Lock screen (hyprlock)" -- "$(readlink -f "$0")" "$@"
  fi
  # A failed Wayland capture can leave hyprlock spinning before it acquires
  # the lock. LockedHint was set by this script and can stay true in that case.
  # Only replace an older locker if Hyprland confirms the session is unlocked,
  # or if asked to with --relock (Mod+L, which also works while locked): hyprlock
  # can hold the lock but be broken, with no surface on one monitor and no
  # password accepted (2026-12-22, after an NVKMS allocation failure). Idle and
  # suspend call this without --relock, so they never kill a working lock screen.
  # SIGKILL leaves the session locked (SIGUSR1 would unlock it), and
  # allow_session_lock_restore lets the new hyprlock take over.
  relock=
  if [[ $1 == "--relock" ]]; then relock=1; fi
  relocking=
  if pid=$(pidof hyprlock); then
    locked=$(hyprctl -j locked 2>/dev/null | jq -r '.locked' 2>/dev/null)
    up=$(ps -o etimes= -p "${pid%% *}" 2>/dev/null)
    if [[ ${up:-0} -lt 5 || ( $locked != false && -z $relock ) ]]; then
      exit 0
    fi
    [[ $locked != false ]] && relocking=1
    # The lock.sh that started it clears LockedHint on its way out: let it finish
    # first, so it can't clear the hint set for the new hyprlock below.
    old_parent=$(ps -o ppid= -p "${pid%% *}" 2>/dev/null | tr -d ' ')
    kill -KILL "${pid%% *}" 2>/dev/null || exit 1
    if [[ $(ps -o args= -p "${old_parent:-0}" 2>/dev/null) == *lock.sh* ]]; then
      timeout 2 tail --pid="$old_parent" -f /dev/null
    fi
  fi
  locked_hint() {
    busctl call org.freedesktop.login1 /org/freedesktop/login1/session/auto \
      org.freedesktop.login1.Session SetLockedHint b "$1" >/dev/null 2>&1
  }
  args=()
  if ! is_yoga_book; then
    # Give each capture its own Wayland connection. A disappearing output (the
    # TV toggling, a DisplayPort monitor dropping off as it sleeps) can
    # invalidate that connection without taking hyprlock or other captures down.
    # Not on the Yoga, whose yoga_lock_conf captures its rotated panels itself.
    capture_dir=$(mktemp -d "${XDG_RUNTIME_DIR:-/tmp}/hyprlock.XXXXXXXX") || exit 1
    trap 'rm -rf -- "$capture_dir"' EXIT
    conf=$capture_dir/hyprlock.conf
    # Outputs without a captured frame (including late arrivals) use this
    # background. Keep hyprlock's client-side fade from requesting screencopy.
    sed -e '/^general[[:space:]]*{/a\    disable_screencopy = true' \
        -e 's/^[[:space:]]*path[[:space:]]*=[[:space:]]*screenshot[[:space:]]*$/    color = rgb(222222)/' \
        "${XDG_CONFIG_HOME:-$HOME/.config}/hypr/hyprlock.conf" >"$conf" || exit 1

    # Relocking: a capture would only show the dead lock screen, so keep the
    # plain background (and ask less of the GPU).
    capture_outputs=()
    [[ -n $relocking ]] || mapfile -t capture_outputs < <(hyprctl -j monitors | jq -r '
      .[] | select(.dpmsStatus != false) | .name | select(test("^[A-Za-z0-9_.-]+$"))
    ')
    capture_pids=()
    for out in "${capture_outputs[@]}"; do
      # Capture in parallel so a stalled frame adds at most one timeout.
      timeout -k 0.2s 1s grim -l 0 -o "$out" "$capture_dir/$out.png" &
      capture_pids+=("$!")
    done
    for i in "${!capture_outputs[@]}"; do
      out=${capture_outputs[i]}
      png=$capture_dir/$out.png
      if wait "${capture_pids[i]}" && [[ -s $png ]]; then
        cat >>"$conf" <<EOF

background {
    monitor = $out
    path = $png
    blur_passes = 3
    blur_size = 8
    noise = 0.02
    brightness = 0.6
    zindex = 0
}
EOF
      fi
    done
  else
    conf=$(yoga_lock_conf)
  fi
  [[ -n $conf ]] && args=(-c "$conf")
  locked_hint true
  # not exec: the hint is cleared when hyprlock goes (unlock, or killed)
  # hyprlock's own log and exit status go to ~/.cache/hyprlock/hyprlock.log: a crash left nothing
  # in the journal or the coredumps (2026-11-09). rc 139 = SIGSEGV, 134 = SIGABRT, 137 = SIGKILL.
  log=${XDG_CACHE_HOME:-$HOME/.cache}/hyprlock/hyprlock.log
  mkdir -p "${log%/*}"
  [[ -f $log && $(stat -c %s "$log") -gt 1048576 ]] && mv -f "$log" "$log.old"
  printf '%s lock.sh pid %s: starting hyprlock\n' "$(date '+%F %T')" "$$" >>"$log"
  hyprlock --verbose "${args[@]}" 2>>"$log"
  rc=$?
  printf '%s lock.sh pid %s: hyprlock exited %s\n' "$(date '+%F %T')" "$$" "$rc" >>"$log"
  # (not if a newer lock.sh has already replaced this hyprlock with its own)
  pidof hyprlock >/dev/null || locked_hint false
  exit $rc
fi

# --relock is only for the hyprlock branch above; swaylock and i3lock get the other arguments
if [[ $1 == "--relock" ]]; then shift; fi

if [[ "$XDG_SESSION_TYPE" == "wayland" ]]; then
  IMAGE=/tmp/i3lock.png
  LOCKARGS="-f"

  for OUTPUT in $(outputs)
  do
    IMAGE=/tmp/$OUTPUT-lock.png
    grim -o $OUTPUT $IMAGE
    corrupt_image $IMAGE $OPERATION
    LOCKARGS="${LOCKARGS} --image ${OUTPUT}:${IMAGE}"
    IMAGES="${IMAGES} ${IMAGE}"
  done
  swaylock $LOCKARGS $@
  rm $IMAGES
else
  scrot /tmp/scrot.png
  corrupt_image /tmp/scrot.png $OPERATION
  i3lock -i /tmp/scrot.png $@
fi

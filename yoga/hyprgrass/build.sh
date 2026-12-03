#!/usr/bin/env bash
# Build hyprgrass (the touch-gesture plugin) with the Yoga patch, for the installed Hyprland, and
# install it as ~/.local/lib/yoga/libhyprgrass.so. `yoga-touch load` loads this file when it was built
# for the running Hyprland (else it falls back to hyprpm's unpatched build); `yoga-touch update` runs
# this script. No root: unlike hyprpm it writes nothing under /var/cache.
#
# yoga.patch: a touch sequence whose first finger lands on the on-screen keyboard (the layer surface
# with namespace "wvkbd") never enters gesture recognition; all its fingers go straight to the
# keyboard until they have all lifted. Without it, holding two modifiers and pressing a key (three
# fingers) was claimed by the three-finger gestures, which cancel the keyboard's touches and so let
# go of the modifiers, and every keyboard tap waited for hold_touches (up to 40 ms) first.
# Also: a touch on the keyboard adds its surface to the active seat grab (hyprland_focus_grab_v1, which
# Noctalia's panels hold), so typing a Wi-Fi password into Noctalia's network panel no longer closes it.
#
# Which hyprgrass commit: the one hyprgrass's own hyprpm.toml pins for the Hyprland commit in the
# installed headers (/usr/include/hyprland/src/version.h), as hyprpm would pick it.
#
# Needs: git meson ninja gcc pkgconf and the Hyprland headers (in the hyprland package); meson fetches
# the wf-touch subproject (network). The stamp file next to the .so records the Hyprland commit and
# the patch's hash, so `yoga-touch` can tell whether the build is current.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
dest=${1:-$HOME/.local/lib/yoga/libhyprgrass.so}
repo=https://github.com/horriblename/hyprgrass
src=${XDG_CACHE_HOME:-$HOME/.cache}/yoga/hyprgrass

hl=$(grep -o '"[0-9a-f]\{40\}"' /usr/include/hyprland/src/version.h | head -n1 | tr -d '"')
[ -n "$hl" ] || { echo "hyprgrass: no Hyprland headers (/usr/include/hyprland)" >&2; exit 1; }

if [ -d "$src/.git" ]; then
  git -C "$src" fetch -q origin
  git -C "$src" checkout -q -f origin/HEAD
else
  mkdir -p "$(dirname "$src")"
  git clone -q "$repo" "$src"
fi
pin=$(grep -o "\[\"$hl\", *\"[0-9a-f]\{40\}\"\]" "$src/hyprpm.toml" | grep -o '[0-9a-f]\{40\}"\]$' | tr -d '"]' || true)
if [ -z "$pin" ]; then
  echo "hyprgrass: hyprpm.toml has no commit for Hyprland $hl yet (too new?); not built" >&2
  exit 1
fi
git -C "$src" checkout -q -f "$pin"
git -C "$src" clean -q -fdx -e subprojects/
git -C "$src" apply "$here/yoga.patch"
( cd "$src" && meson setup build -Dbuildtype=release >/dev/null && ninja -C build >/dev/null )

mkdir -p "$(dirname "$dest")"
install -m755 "$src/build/src/libhyprgrass.so" "$dest.new"
mv -f "$dest.new" "$dest"       # a rename: a copy Hyprland has mapped stays intact
printf '%s %s\n' "$hl" "$(sha256sum "$here/yoga.patch" | cut -d' ' -f1)" > "$dest.stamp"
echo "installed $dest (hyprgrass $pin for Hyprland $hl)"

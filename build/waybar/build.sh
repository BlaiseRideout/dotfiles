#!/bin/sh
# Build Waybar into a private prefix, checked out at an unreleased master commit
# (pinned in ansible/setup.yaml) because the tray's ignore-list and icon
# wildcards aren't in 0.15.0 yet (Arch's version).
#
# Needs the waybar package's dependencies, plus meson and ninja (Arch/CachyOS).
#
# Optional features are off apart from the ones the config uses (tray,
# pulseaudio, backlight via udev). Re-run to rebuild.
set -eu

SRC=${SRC:-$HOME/.local/src/waybar}   # the Waybar checkout
PREFIX=${PREFIX:-$HOME/.local/opt/waybar}

# Waybar master also enumerates the "leds" subsystem for keyboard backlights, with
# no filter, so on a desktop the backlight module latches onto Caps Lock and
# similar LEDs and shows a bogus "0%". Backlights proper are unaffected.
sed -i '/udev_enumerate_add_match_subsystem(enumerate.get(), "leds");/d' \
  "$SRC/src/util/backlight_backend.cpp"

rm -rf "$SRC/build"
meson setup "$SRC/build" "$SRC" --prefix="$PREFIX" --buildtype=release \
  -Dauto_features=disabled -Dtests=disabled -Dman-pages=disabled -Dsystemd=disabled \
  -Ddbusmenu-gtk=enabled -Dpulseaudio=enabled -Dlibudev=enabled -Dlibevdev=enabled
ninja -C "$SRC/build"
ninja -C "$SRC/build" install

echo "==> installed $("$PREFIX/bin/waybar" --version)"

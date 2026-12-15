#!/usr/bin/env bash
# Build against CachyOS GTK4 and layer-shell. Requires Rust 1.97+, cargo,
# pkgconf, gtk4, gtk4-layer-shell, and the standard build tools.
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
version=0.7.0
crate="nwg-dock-$version"
checksum=692f57874dbd7c2c5d1675e91c2471ec778367a9de46daa719af3300235bfa2f
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

archive="$work/$crate.crate"
for cached in "${CARGO_HOME:-$HOME/.cargo}"/registry/cache/*/"$crate.crate"; do
    if [[ -f "$cached" ]]; then
        cp -- "$cached" "$archive"
        break
    fi
done
if [[ ! -f "$archive" ]]; then
    curl --fail --silent --show-error --location \
        "https://static.crates.io/crates/nwg-dock/$crate.crate" --output "$archive"
fi
printf '%s  %s\n' "$checksum" "$archive" | sha256sum --check

tar -xf "$archive" -C "$work"
cd -- "$work/$crate"
for change in "$here"/*.patch; do
    patch --batch --forward -p1 < "$change"
done

export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/nwg-dock/target}
cargo build --locked --release

data_home=${XDG_DATA_HOME:-$HOME/.local/share}
install -Dm644 -t "$data_home/nwg-dock-hyprland/images" data/nwg-dock-hyprland/images/*.svg
install -Dm644 -t "$data_home/nwg-dock-hyprland" data/nwg-dock-hyprland/{style.css,config.example.toml}
install -Dm755 "$CARGO_TARGET_DIR/release/nwg-dock" "$HOME/.local/bin/nwg-dock"
install -Dm644 /dev/null "$data_home/nwg-dock-hyprland/session-control"

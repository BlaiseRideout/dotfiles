#!/usr/bin/env bash
# Build against CachyOS GTK4 and layer-shell. Requires Rust 1.97+, cargo,
# pkgconf, gtk4, gtk4-layer-shell, and the standard build tools.
# --if-changed (Ansible) skips the build if the installed dock was built from
# this script and these patches.
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
version=0.7.0
crate="nwg-dock-$version"
checksum=692f57874dbd7c2c5d1675e91c2471ec778367a9de46daa719af3300235bfa2f
common_checksum=c0cbfa6d9576361567777c19334151c20a763f91b6bf7a576511ff848c5c481b
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
data_home=${XDG_DATA_HOME:-$HOME/.local/share}
stamp="$data_home/nwg-dock-hyprland/build-hash"
hash=$(cd -- "$here" && sha256sum build.sh ./*.patch nwg-common/*.patch | sha256sum | cut -d' ' -f1)
if [[ ${1-} == --if-changed && -x "$HOME/.local/bin/nwg-dock" && -f $stamp && $(<"$stamp") == "$hash" ]]; then
    echo unchanged
    exit
fi

# Download a crate (or take cargo's cached copy), check it and unpack it in $work.
unpack() { # name version sha256
    local archive="$work/$1-$2.crate" cached
    for cached in "${CARGO_HOME:-$HOME/.cargo}"/registry/cache/*/"$1-$2.crate"; do
        if [[ -f "$cached" ]]; then
            cp -- "$cached" "$archive"
            break
        fi
    done
    if [[ ! -f "$archive" ]]; then
        curl --fail --silent --show-error --location \
            "https://static.crates.io/crates/$1/$1-$2.crate" --output "$archive"
    fi
    printf '%s  %s\n' "$3" "$archive" | sha256sum --check
    tar -xf "$archive" -C "$work"
}

apply() { # patch directory
    for change in "$1"/*.patch; do
        patch --batch --forward -p1 < "$change"
    done
}

unpack nwg-dock "$version" "$checksum"
unpack nwg-common "$version" "$common_checksum"
(cd -- "$work/nwg-common-$version" && apply "$here/nwg-common")

cd -- "$work/$crate"
apply "$here"
# Use the patched nwg-common. Its lock entry loses the registry source, so that
# --locked still holds for everything else.
printf '\n[patch.crates-io]\nnwg-common = { path = "../nwg-common-%s" }\n' "$version" >> Cargo.toml
sed -i '/^name = "nwg-common"$/,/^$/{/^source = /d;/^checksum = /d}' Cargo.lock

export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/nwg-dock/target}
cargo build --locked --release

install -Dm644 -t "$data_home/nwg-dock-hyprland/images" data/nwg-dock-hyprland/images/*.svg
install -Dm644 -t "$data_home/nwg-dock-hyprland" data/nwg-dock-hyprland/{style.css,config.example.toml}
install -Dm755 "$CARGO_TARGET_DIR/release/nwg-dock" "$HOME/.local/bin/nwg-dock"
install -Dm644 /dev/null "$data_home/nwg-dock-hyprland/session-control"
printf '%s\n' "$hash" > "$stamp"

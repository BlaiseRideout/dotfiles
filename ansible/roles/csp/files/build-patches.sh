#!/usr/bin/env bash
set -euo pipefail

patches=$1
output=$2
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
cd "$work"

curl -fsSL --retry 3 -o wine.tar.xz https://dl.winehq.org/wine/source/11.x/wine-11.20.tar.xz
curl -fsSL --retry 3 -o staging.tar.gz https://codeload.github.com/wine-staging/wine-staging/tar.gz/refs/tags/v11.20
sha256sum --check <<'CHECKSUMS'
eac8ca448f9c0087f963026b4dc276d1e2b7fbb64056edc093e59bbb7e56fe28  wine.tar.xz
e383e43450c55fe476b7b33e83121af9295741bc43551204604cecd603a41014  staging.tar.gz
CHECKSUMS
tar -xJf wine.tar.xz
tar -xzf staging.tar.gz
cd wine-11.20

for staging_patch in ../wine-staging-11.20/patches/dcomp-DCompositionCreateDevice2/00*.patch; do
    patch --batch -p1 < "$staging_patch"
done
patch --batch -p1 < "$patches/dcomp-shared-visual.patch"
patch --batch -p1 < "$patches/d2d1-source-copy.patch"
./configure --enable-win64 --without-x --without-wayland --without-freetype
make -j8 dlls/dcomp/x86_64-windows/dcomp.dll dlls/d2d1/x86_64-windows/d2d1.dll
mkdir -p "$output"
for dll in dcomp d2d1; do
    llvm-strip --strip-debug -o "$output/$dll.dll" "dlls/$dll/x86_64-windows/$dll.dll"
done

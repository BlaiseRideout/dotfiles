#!/usr/bin/env bash
set -euo pipefail

docs=$(realpath "$1")
data=$2
renderer=$3
dxvk=$4
vkd3d=$5
sync=$6
software_gl=$7
webview_software_raster=$8
dxvk_per_app=${9:-true}
gl_no_vsync=${10:-true}
here=$(dirname "$(realpath "$0")")
app=com.usebottles.bottles
bottle=CSP-wine11
runner=kron4ek-wine-11.20-staging-amd64
dxvk_version=dxvk-2.5.2
vkd3d_version=vkd3d-proton-2.14.1
prefix=$data/bottles/$bottle
runner_dir=$data/runners/$runner
dll_dir=$runner_dir/lib/wine/x86_64-windows

cli() { flatpak run --command=bottles-cli "$app" "$@"; }

flatpak --user remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
if ! flatpak --user info "$app" >/dev/null; then
    flatpak --user install --noninteractive flathub "$app"
    echo 'CSP changed: installed Bottles'
fi

mkdir -p "$data"
exec 9>"$data/.csp-setup.lock"
flock 9

components=()
[[ -x $runner_dir/bin/wine ]] || components+=("runner:$runner")
[[ -d $data/vkd3d/$vkd3d_version ]] || components+=("vkd3d:$vkd3d_version")
has_dxvk=false
if [[ -d $data/dxvk ]] && compgen -G "$data/dxvk/dxvk-*" >/dev/null; then
    has_dxvk=true
fi
if [[ $dxvk == true && $has_dxvk == false ]]; then
    components+=("dxvk:$dxvk_version")
fi
if (( ${#components[@]} )); then
    flatpak run --filesystem="$docs":ro --command=python3 "$app" \
        "$docs/bottles-install-components.py" "${components[@]}"
    echo 'CSP changed: installed Wine components'
fi
test -x "$runner_dir/bin/wine"
test -d "$data/vkd3d/$vkd3d_version"
if [[ $dxvk == true ]]; then compgen -G "$data/dxvk/dxvk-*" >/dev/null; fi

patches=$docs/wine-patches
build_id=$(cat "$here/build-patches.sh" "$patches/"{dcomp-shared-visual,d2d1-source-copy}.patch | sha256sum | cut -d ' ' -f 1)
output=$data/csp-builds/$build_id
if [[ ! -s $output/dcomp.dll || ! -s $output/d2d1.dll ]]; then
    "$here/build-patches.sh" "$patches" "$output"
fi
for dll in dcomp d2d1; do
    if ! cmp -s "$output/$dll.dll" "$dll_dir/$dll.dll"; then
        if [[ ! -e $dll_dir/$dll.dll.orig ]]; then
            cp -p "$dll_dir/$dll.dll" "$dll_dir/$dll.dll.orig"
        fi
        install -m 0644 "$output/$dll.dll" "$dll_dir/$dll.dll.csp-new"
        mv -f "$dll_dir/$dll.dll.csp-new" "$dll_dir/$dll.dll"
        echo "CSP changed: installed patched $dll.dll"
    fi
done

if [[ ! -s $prefix/bottle.yml ]]; then
    new=(new --bottle-name "$bottle" --environment application --arch win64
        --runner "$runner" --vkd3d "$vkd3d_version")
    if [[ $dxvk == true ]]; then new+=(--dxvk "$dxvk_version"); fi
    flatpak run --env=WINEDLLOVERRIDES=mscoree,mshtml=d --command=bottles-cli "$app" "${new[@]}"
    echo 'CSP changed: created bottle'
fi
test -s "$prefix/bottle.yml"

if [[ $sync == auto ]]; then
    sync=fsync
    if flatpak run --command=test "$app" -w /dev/ntsync; then sync=ntsync; fi
fi

flatpak run --filesystem="$here":ro --command=python3 "$app" "$here/settings.py" \
    "$prefix/bottle.yml" "$runner" "$renderer" "$dxvk" "$vkd3d" "$sync" \
    "$dxvk_version" "$vkd3d_version" "$software_gl" "$webview_software_raster" "$gl_no_vsync"

if [[ ! -e $prefix/.csp-wine11-registry ]]; then
    flatpak run --env="WINEPREFIX=$prefix" --env='WINEDLLOVERRIDES=mscoree,mshtml=d;winemenubuilder.exe=d' \
        --env=WINEDEBUG=-all --command=sh "$app" -ec '
            "$1/bin/wine" winecfg -v win10
            "$1/bin/wine" reg add "HKCU\Software\Wine\AppDefaults\msedgewebview2.exe\DllOverrides" /v dcomp /d builtin /f
            "$1/bin/wineserver" -w
        ' sh "$runner_dir"
    touch "$prefix/.csp-wine11-registry"
    echo 'CSP changed: configured Windows version and WebView2 registry'
fi

if [[ $(cat "$prefix/.csp-wine11-renderer" 2>/dev/null || true) != "$renderer" ]]; then
    flatpak run --env="WINEPREFIX=$prefix" --env='WINEDLLOVERRIDES=mscoree,mshtml=d;winemenubuilder.exe=d' \
        --env=WINEDEBUG=-all --command=sh "$app" -ec '
            "$1/bin/wine" reg add "HKCU\Software\Wine\Direct3D" /v renderer /d "$2" /f
            "$1/bin/wineserver" -w
        ' sh "$runner_dir" "$renderer"
    printf '%s\n' "$renderer" > "$prefix/.csp-wine11-renderer"
    echo "CSP changed: set Wine Direct3D renderer to $renderer"
fi

dxvk_mode="off"
if [[ $dxvk == true ]]; then
    dxvk_mode=$([[ $dxvk_per_app == true ]] && echo "per-app" || echo "global")
fi
if [[ $(cat "$prefix/.csp-wine11-dxvk-mode" 2>/dev/null || true) != "$dxvk_mode" ]]; then
    flatpak run --env="WINEPREFIX=$prefix" --env='WINEDLLOVERRIDES=mscoree,mshtml=d;winemenubuilder.exe=d' \
        --env=WINEDEBUG=-all --command=sh "$app" -ec '
            mode=$2
            for dll in d3d8 d3d9 d3d10core d3d11 dxgi; do
                if [ "$mode" = "per-app" ]; then
                    "$1/bin/wine" reg add "HKCU\Software\Wine\DllOverrides" /v "$dll" /d builtin /f
                    "$1/bin/wine" reg add "HKCU\Software\Wine\AppDefaults\CLIPStudioPaint.exe\DllOverrides" /v "$dll" /d "native,builtin" /f
                    "$1/bin/wine" reg add "HKCU\Software\Wine\AppDefaults\msedgewebview2.exe\DllOverrides" /v "$dll" /d builtin /f
                elif [ "$mode" = "global" ]; then
                    "$1/bin/wine" reg add "HKCU\Software\Wine\DllOverrides" /v "$dll" /d "native,builtin" /f
                    "$1/bin/wine" reg delete "HKCU\Software\Wine\AppDefaults\CLIPStudioPaint.exe\DllOverrides" /v "$dll" /f 2>/dev/null || true
                    "$1/bin/wine" reg delete "HKCU\Software\Wine\AppDefaults\msedgewebview2.exe\DllOverrides" /v "$dll" /f 2>/dev/null || true
                else
                    "$1/bin/wine" reg add "HKCU\Software\Wine\DllOverrides" /v "$dll" /d builtin /f
                    "$1/bin/wine" reg delete "HKCU\Software\Wine\AppDefaults\CLIPStudioPaint.exe\DllOverrides" /v "$dll" /f 2>/dev/null || true
                    "$1/bin/wine" reg add "HKCU\Software\Wine\AppDefaults\msedgewebview2.exe\DllOverrides" /v "$dll" /d builtin /f
                fi
            done
            "$1/bin/wine" reg add "HKCU\Software\Wine\AppDefaults\msedgewebview2.exe\DllOverrides" /v dcomp /d builtin /f
            "$1/bin/wineserver" -w
        ' sh "$runner_dir" "$dxvk_mode"
    printf '%s\n' "$dxvk_mode" > "$prefix/.csp-wine11-dxvk-mode"
    echo "CSP changed: configured DXVK DLL overrides ($dxvk_mode)"
fi

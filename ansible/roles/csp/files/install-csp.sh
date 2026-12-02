#!/usr/bin/env bash
set -euo pipefail

data=$1
url=$2
checksum=${3#sha256:}
app=com.usebottles.bottles
prefix=$data/bottles/CSP-wine11
runner=$data/runners/kron4ek-wine-11.20-staging-amd64
installer=$data/CSP_515w_setup.exe
programs="$prefix/drive_c/Program Files"

installed() {
    [[ -d $programs ]] && [[ -n $(find "$programs" -iname CLIPStudioPaint.exe -type f -print -quit) ]]
}

exec 9>"$data/.csp-setup.lock"
flock 9
if installed; then exit 0; fi

verify() { [[ -f $1 ]] && printf '%s  %s\n' "$checksum" "$1" | sha256sum --check --status; }
if ! verify "$installer"; then
    staged=$(mktemp "$data/.CSP-setup.XXXXXXXX")
    trap 'rm -f -- "$staged"' EXIT
    curl -fsSL --retry 3 --connect-timeout 15 -o "$staged" "$url"
    if ! verify "$staged"; then
        echo "CSP installer checksum mismatch: $url" >&2
        exit 1
    fi
    mv -f "$staged" "$installer"
fi

started=$(mktemp "$data/.CSP-start.XXXXXXXX")
trap 'rm -f -- "$started" "${staged:-}"' EXIT
status=0
timeout --kill-after=10s 180s flatpak run --env="WINEPREFIX=$prefix" \
    --env='WINEDLLOVERRIDES=mscoree=d;winemenubuilder.exe=d' \
    --env=WINEDEBUG=-all --command="$runner/bin/wine" "$app" "$installer" /S /v/qn || status=$?

if (( status == 124 )); then
    # InstallShield can keep waiting for EdgeUpdate after both packages report success.
    temp="$prefix/drive_c/users/$USER/AppData/Local/Temp"
    edge="$prefix/drive_c/Program Files (x86)/Microsoft/EdgeWebView"
    for product in 'CLIP STUDIO PAINT' 'CLIP STUDIO'; do
        found=false
        while IFS= read -r -d "" log; do
            if tr -d '\r' < "$log" | grep -Fx "Name=$product" >/dev/null &&
               tr -d '\r' < "$log" | grep -Fx 'ResultCode=0' >/dev/null; then
                found=true
                break
            fi
        done < <(find "$temp" -name setup.log -newer "$started" -print0)
        if [[ $found == false ]]; then
            echo "CSP installer timed out before $product reported success." >&2
            exit "$status"
        fi
    done
    if ! installed || [[ -z $(find "$edge" -iname msedgewebview2.exe -type f -print -quit) ]]; then
        echo 'CSP installer timed out before CSP and WebView2 were installed.' >&2
        exit "$status"
    fi
    flatpak run --env="WINEPREFIX=$prefix" --command="$runner/bin/wineserver" "$app" -k
elif (( status != 0 )); then
    exit "$status"
fi

if ! installed; then
    echo 'CSP installer completed without installing CLIPStudioPaint.exe.' >&2
    exit 1
fi
echo 'CSP changed: installed the editor'

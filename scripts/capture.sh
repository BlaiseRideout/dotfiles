#!/usr/bin/env bash
# capture.sh record: record a selected region with system audio; run again to stop.
# capture.sh ocr:    copy the text in a selected region to the clipboard.
set -euo pipefail

case "${1:-}" in
  ocr)
    region=$(slurp) || exit 0
    text=$(grim -s 2 -g "$region" - | tesseract stdin stdout)
    if [[ -z ${text//[[:space:]]/} ]]; then
      notify-send "OCR found no text"
      exit 0
    fi
    printf '%s' "$text" | wl-copy
    notify-send "OCR copied to clipboard"
    ;;
  record)
    if pkill -INT -f '^gpu-screen-recorder'; then
      notify-send "Recording saved"
      exit 0
    fi
    region=$(slurp -f '%wx%h+%x+%y') || exit 0
    dir="$(xdg-user-dir VIDEOS)/recordings"
    mkdir -p "$dir"
    notify-send -t 1500 "Recording started"
    # HEVC: H.264 on NVENC stops at 4096 wide, narrower than the ultrawide
    exec gpu-screen-recorder -w region -region "$region" -f 60 -k hevc \
      -a default_output -o "$dir/$(date +%F_%H-%M-%S).mp4"
    ;;
  *)
    echo "usage: ${0##*/} record|ocr" >&2
    exit 2
    ;;
esac

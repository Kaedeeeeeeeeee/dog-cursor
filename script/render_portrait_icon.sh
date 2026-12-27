#!/usr/bin/env bash
# Render from the shared model, never from a previous app or reference image.
set -euo pipefail
renderer="$1"
output="$2"
shift 2
work=$(mktemp -d "${TMPDIR:-/tmp}/DoudouIcon-XXXXXXXX")
trap 'rm -rf "$work"' EXIT
icons="$work/Portrait.iconset"
mkdir -p "$icons"
"$renderer" "$@" --view icon --w 1024 --h 1024 --q 2 --out "$icons/icon_512x512@2x.png"
for pt in 16 32 128 256 512; do
  sips -z "$pt" "$pt" "$icons/icon_512x512@2x.png" --out "$icons/icon_${pt}x${pt}.png" >/dev/null
  if [[ "$pt" -lt 512 ]]; then
    sips -z "$((pt*2))" "$((pt*2))" "$icons/icon_512x512@2x.png" --out "$icons/icon_${pt}x${pt}@2x.png" >/dev/null
  fi
done
iconutil -c icns "$icons" -o "$output"

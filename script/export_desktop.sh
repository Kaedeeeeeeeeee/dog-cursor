#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product RedCollar
bin="$(swift build -c release --show-bin-path)"
swiftc -target arm64-apple-macos14.0 -parse-as-library -O -I "$bin" "$bin/WheatKit.o" \
    "$bin/RedCollarKit.o" Sources/RedCollar/DesktopPanels.swift script/desktop_preview.swift -o "$bin/DesktopPreview"
mkdir -p dist/DoudouCursor
out="$PWD/dist/DoudouCursor/DoudouCursor-desktop"
"$bin/DesktopPreview" | ffmpeg -v error -y -f rawvideo -pixel_format bgra -s 1440x840 -framerate 30 -i - \
    -vf 'scale=out_color_matrix=bt709:out_range=tv' -color_primaries bt709 -colorspace bt709 -color_trc bt709 \
    -an -pix_fmt yuv420p -c:v libx264 -crf 15 -movflags +faststart "$out.mp4"
ffmpeg -v error -y -ss 2.1 -i "$out.mp4" -frames:v 1 "$out.png"
ffmpeg -v error -y -i "$out.mp4" -filter_complex \
    'fps=20,scale=864:-1:flags=lanczos,split[x][y];[x]palettegen=stats_mode=diff[p];[y][p]paletteuse=dither=bayer:bayer_scale=4' \
    -loop 0 "$out.gif"

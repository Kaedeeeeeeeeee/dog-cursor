#!/usr/bin/env bash
# Rebuild all media directly from the interactive 3D engine.
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-all}"
case "$mode" in all|stills|gif|small|mp4) ;; *) echo 'usage: script/export_redcollar.sh [all|stills|gif|small|mp4]' >&2; exit 2 ;; esac
command -v ffmpeg >/dev/null
command -v ffprobe >/dev/null
swift build -c release --product RedCollarRender
render="$(swift build -c release --show-bin-path)/RedCollarRender"
case "${2:-}" in
  --doudou) product=Doudou; title=豆豆; crf=15 ;;
  '') product=RedCollar; title=红项圈; crf=15 ;;
  *) echo 'Unknown edition' >&2; exit 2 ;;
esac
dest="$PWD/dist/$product"
mkdir -p "$dest"
work="$(mktemp -d "$PWD/.build/$product-media-XXXXXX")"
trap 'rm -rf "$work"' EXIT
draw() {
  if [[ "$product" = Doudou ]]; then "$render" --doudou "$@"
  else "$render" "$@"; fi
}

if [[ "$mode" = all || "$mode" = stills ]]; then
  for view in front side glance three; do
    draw --view "$view" --q 2 --w 1600 --h 1440 --out "$work/$product-$view.png"
  done
  draw --view full --q 2 --scale 0.262 --w 2048 --h 1360 --out "$work/$product-full.png"
  draw --view chest --q 2 --w 1200 --h 1520 --out "$work/$product-chest.png"
  draw --view rest --q 2 --w 2048 --h 1440 --out "$work/$product-rest.png"
  draw --view sit --q 2 --w 1440 --h 1824 --out "$work/$product-sit.png"
  # Six angles, with their own framing for the two wide rows. Render the
  # seated view in the exact size needed by the montage to avoid any padding.
  if [[ "$product" = Doudou ]]; then
    # A slightly closer smile from the greeting, separate from the exact matched pair.
    draw --view front --smile 0.68 --scale 0.544 --y 2.193 --q 2 --w 1600 --h 1440 --out "$work/Doudou-smile.png"
    portrait="$work/Doudou-smile.png"
    draw --view hello --time 0 --q 2 --w 1440 --h 1824 --out "$work/Doudou-listen.png"
    draw --view hello --time 1.58 --q 2 --w 1440 --h 1824 --out "$work/Doudou-hello.png"
    draw --view hello --time 1.58 --q 2 --w 780 --h 858 --out "$work/seated.png"
    # Use the first edition's original delivered images if available. The
    # fallback uses the same CLI and lens as the new edition, in a scratch dir.
    legacy="$PWD/dist/RedCollar"
    if [[ -f "$legacy/RedCollar-front.png" && -f "$legacy/RedCollar-full.png" ]]; then
      cp "$legacy/RedCollar-front.png" "$work/before-front.png"
      cp "$legacy/RedCollar-full.png" "$work/before-full.png"
    else
      "$render" --view front --q 2 --w 1600 --h 1440 --out "$work/before-front.png"
      "$render" --view full --q 2 --scale 0.262 --w 2048 --h 1360 --out "$work/before-full.png"
    fi
    matched=(--view sit --q 2 --w 1500 --h 1302)
    "$render" "${matched[@]}" --out "$work/before-matched.png"
    draw "${matched[@]}" --out "$work/Doudou-matched.png"
    swift script/doudou_board.swift "$work"
    mv "$work/Doudou-matched.png" "$work/after-matched.png"
  else
    portrait="$work/$product-front.png"
    draw --view sit --q 2 --w 780 --h 858 --out "$work/seated.png"
  fi
  draw --view full --q 2 --scale 0.259 --w 1140 --h 774 --out "$work/standing.png"
  ffmpeg -hide_banner -nostdin -loglevel error -y \
    -i "$portrait" -i "$work/$product-glance.png" \
    -i "$work/seated.png" -i "$work/$product-rest.png" \
    -i "$work/$product-three.png" -i "$work/standing.png" \
    -filter_complex '[0]scale=1000:900:flags=lanczos[a];[1]scale=1000:900:flags=lanczos[b];[3]scale=1220:858:flags=lanczos[c];[4]scale=860:774:flags=lanczos[d];[a][b][2][c][d][5]xstack=inputs=6:layout=0_0|1008_0|0_908|788_908|0_1774|868_1774:fill=0xfffdf7[out]' \
    -map '[out]' -frames:v 1 -pix_fmt rgb24 "$work/$product-views.png"
fi
make_gif() {
  local name="$1" width="$2" height="$3"
  shift 3
  draw --movie --fps 25 --w "$width" --h "$height" --q 2 "$@" |
    ffmpeg -hide_banner -loglevel error -nostdin -y -f rawvideo -pix_fmt bgra \
      -video_size "${width}x${height}" -framerate 25 -i pipe:0 \
      -filter_complex '[0:v]split[a][b];[a]palettegen=stats_mode=diff:max_colors=256[pal];[b][pal]paletteuse=dither=sierra2_4a:diff_mode=rectangle' \
      -an -loop 0 -gifflags +transdiff -f gif "$work/$name.gif"
}
if [[ "$mode" = all || "$mode" = gif ]]; then
  make_gif "$product" 960 540
  if [[ "$product" = Doudou ]]; then make_gif Doudou-paw 736 920 --paw; fi
fi
if [[ "$mode" = all || "$mode" = small ]]; then make_gif "$product-small" 384 128 --small; fi
if [[ "$mode" = all || "$mode" = mp4 ]]; then
  draw --movie --w 1920 --h 1080 --q 2 --fps 60 |
    ffmpeg -hide_banner -loglevel error -nostdin -y -f rawvideo -pix_fmt bgra \
      -video_size 1920x1080 -framerate 60 -i pipe:0 \
      -an -vf 'scale=in_range=full:out_range=limited:out_color_matrix=bt709,format=yuv420p' \
      -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:v libx264 -preset medium -crf "$crf" \
      -movflags +faststart -metadata title="$title" "$work/$product.mp4"
fi
for media in "$work"/"$product"*; do
  bytes="$(stat -f%z "$media")"
  [[ "$bytes" -lt 50000000 && "$bytes" -gt 0 ]]
  printf '%10d bytes  %s\n' "$bytes" "$(basename "$media")"
  mv "$media" "$dest/"
done

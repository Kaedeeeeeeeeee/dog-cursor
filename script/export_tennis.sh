#!/usr/bin/env bash
# All frames come from the same on-device Metal renderer as DoudouPlay.app.
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-all}"
case "$mode" in
  all|stills|gif|small|mp4|gait) ;;
  *) echo 'usage: script/export_tennis.sh [all|stills|gif|small|mp4|gait]' >&2; exit 2 ;;
esac
command -v ffmpeg >/dev/null
command -v ffprobe >/dev/null
swift build -c release --product RedCollarRender
render="$(swift build -c release --show-bin-path)/RedCollarRender"
dest="$PWD/dist/DoudouPlay"
mkdir -p "$dest"
work="$(mktemp -d "$PWD/.build/DoudouPlay-media-XXXXXX")"
trap 'rm -rf "$work"' EXIT
palette='split[a][b];[a]palettegen=stats_mode=diff:max_colors=256[pal];[b][pal]paletteuse=dither=sierra2_4a:diff_mode=rectangle'
draw() {
  "$render" --tennis --q 2 "$@"
}
install_media() {
  local media="$1" bytes
  bytes="$(stat -f%z "$media")"
  if (( bytes <= 0 || bytes >= 50000000 )); then
    printf 'Bad media size %d for %s\n' "$bytes" "$media" >&2
    exit 1
  fi
  printf '%10d bytes  %s\n' "$bytes" "$(basename "$media")"
  mv "$media" "$dest/"
}
make_gif() {
  local name="$1" width="$2" height="$3"
  shift 3
  draw --movie --fps 25 --w "$width" --h "$height" "$@" |
    ffmpeg -hide_banner -loglevel error -nostdin -y -f rawvideo -pix_fmt bgra \
      -video_size "${width}x${height}" -framerate 25 -i pipe:0 \
      -filter_complex "[0:v]$palette" -an -loop 0 -gifflags +transdiff -f gif "$work/$name.gif"
  install_media "$work/$name.gif"
}
make_movie() {
  local name="$1" title="$2" fps="$3"
  shift 3
  draw --movie --w 1920 --h 1080 "$@" |
    ffmpeg -hide_banner -loglevel error -nostdin -y -f rawvideo -pix_fmt bgra \
      -video_size 1920x1080 -framerate "$fps" -i pipe:0 \
      -an -vf 'scale=in_range=full:out_range=limited:out_color_matrix=bt709,format=yuv420p' \
      -colorspace bt709 -color_primaries bt709 -color_trc bt709 \
      -c:v libx264 -preset medium -crf 15 -maxrate 17M -bufsize 20M \
      -movflags +faststart -metadata title="$title" "$work/$name.mp4"
  install_media "$work/$name.mp4"
}
if [[ $mode = all || $mode = stills ]]; then
  draw --compare --time 3.135 --out "$work/DoudouPlay-gait.png"
  draw --demo --portrait --time 11.42 --heading 1.798 --w 1600 --h 1440 --out "$work/DoudouPlay-catch.png"
  draw --demo --time 3.43 --w 1920 --h 1080 --scale 0.263 --anchorX 0.476 --anchorY 0.46 --out "$work/DoudouPlay-pounce.png"
  draw --demo --time 7.12 --w 1920 --h 1080 --out "$work/DoudouPlay-aim.png"
  for media in "$work"/*.png; do install_media "$media"; done
fi
if [[ $mode = all || $mode = small ]]; then make_gif DoudouPlay-small 384 128 --small; fi
if [[ $mode = all || $mode = gif ]]; then make_gif DoudouPlay 960 540; fi
if [[ $mode = all || $mode = mp4 ]]; then make_movie DoudouPlay '豆豆 · 玩网球' 60 --fps 60; fi
if [[ $mode = all || $mode = gait ]]; then
  # All 576 simulation ticks, one frame per tick, played at 30 Hz instead of 120 Hz.
  make_movie DoudouPlay-gait '豆豆 · 侧面步态对照 0.25×' 30 --compare
  ffmpeg -hide_banner -loglevel error -nostdin -y -i "$dest/DoudouPlay-gait.mp4" \
    -filter_complex "[0:v]fps=25,scale=864:486:flags=lanczos,$palette" \
    -an -loop 0 -gifflags +transdiff -f gif "$work/DoudouPlay-gait.gif"
  install_media "$work/DoudouPlay-gait.gif"
fi

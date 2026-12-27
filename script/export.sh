#!/usr/bin/env bash
# Encode raw BGRA frames supplied by the same Metal renderer the app uses.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
command -v ffmpeg >/dev/null
command -v ffprobe >/dev/null
swift build -c release --product WheatRender
render="$(swift build -c release --show-bin-path)/WheatRender"
mkdir -p dist
dest="$PWD/dist"
mode="${1:-all}"
if [[ "$mode" != "all" && "$mode" != "gif" && "$mode" != "mp4" && "$mode" != "cover" && "$mode" != "small" ]]; then
  echo "usage: $0 [all|gif|mp4|cover|small]" >&2
  exit 2
fi
if [[ "$mode" = all || "$mode" = cover ]]; then
  "$render" --demo --time 0.18 --w 1920 --h 1080 --q 3 --out "$dest/Wheat.png"
fi
if [[ "$mode" = all || "$mode" = gif ]]; then
  "$render" --movie --w 960 --h 540 --q 2 --fps 25 |
    ffmpeg -nostdin -y -hide_banner -loglevel error -f rawvideo -pixel_format bgra -video_size 960x540 -framerate 25 -i pipe:0 \
    -filter_complex '[0:v]split[a][b];[a]palettegen=stats_mode=diff:max_colors=256[pal];[b][pal]paletteuse=dither=sierra2_4a:diff_mode=rectangle' \
    -an -loop 0 -gifflags +transdiff -f gif "$dest/Wheat.gif"
fi
if [[ "$mode" = all || "$mode" = small ]]; then
  "$render" --movie --small --w 384 --h 128 --q 3 --fps 25 |
    ffmpeg -nostdin -y -hide_banner -loglevel error -f rawvideo -pixel_format bgra -video_size 384x128 -framerate 25 -i pipe:0 \
    -filter_complex '[0:v]split[a][b];[a]palettegen=stats_mode=diff:max_colors=256[pal];[b][pal]paletteuse=dither=sierra2_4a:diff_mode=rectangle' \
    -an -loop 0 -gifflags +transdiff -f gif "$dest/Wheat-small.gif"
  ffprobe -v error -count_frames -show_entries stream=codec_name,width,height,avg_frame_rate,nb_read_frames,duration:format=size -of compact "$dest/Wheat-small.gif"
  test "$(stat -f%z "$dest/Wheat-small.gif")" -lt 50000000
fi
if [[ "$mode" = all || "$mode" = mp4 ]]; then
  "$render" --movie --w 1920 --h 1080 --q 2 --fps 60 |
    ffmpeg -nostdin -y -hide_banner -loglevel error -f rawvideo -pixel_format bgra -video_size 1920x1080 -framerate 60 -i pipe:0 \
    -an -vf 'scale=in_range=full:out_range=limited:out_color_matrix=bt709,format=yuv420p' \
    -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:v libx264 -preset medium -crf 15 \
    -movflags +faststart -metadata title='小麦 · 柯基鼠标' "$dest/Wheat.mp4"
fi
for ext in gif mp4; do
  file="$dest/Wheat.$ext"
  if [[ -f "$file" && ( "$mode" = all || "$mode" = "$ext" ) ]]; then
    ffprobe -v error -count_frames -show_entries stream=codec_name,width,height,avg_frame_rate,nb_read_frames,duration:format=size -of compact "$file"
    test "$(stat -f%z "$file")" -lt 50000000
  fi
done

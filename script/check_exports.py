#!/usr/bin/env python3
"""Inspect delivered frames and metadata. FFmpeg is needed only by the exporter and this check."""
from pathlib import Path
from statistics import median
import json
import subprocess

directory = Path(__file__).resolve().parent.parent / "dist"


def inspect(filename, codec, width, height, count, fps):
    file = directory / filename
    probe = subprocess.check_output([
        "ffprobe", "-v", "error", "-count_frames", "-show_streams", "-show_format", "-of", "json", str(file)
    ])
    info = json.loads(probe)
    assert len(info["streams"]) == 1, "The preview must have only one video track"
    stream = info["streams"][0]
    assert stream["codec_name"] == codec and stream["codec_type"] == "video"
    assert (stream["width"], stream["height"]) == (width, height)
    assert int(stream["nb_read_frames"]) == count
    assert stream["avg_frame_rate"] == f"{fps}/1"
    assert abs(float(info["format"]["duration"]) - 12.0) < 0.001
    assert 0 < file.stat().st_size < 50_000_000
    if codec == "gif":
        assert b"NETSCAPE2.0\x03\x01\x00\x00" in file.read_bytes()[:4096], "Missing infinite loop"
    else:
        assert stream["pix_fmt"] == "yuv420p"
    # Check for empty frames and for a visible cut across the looping boundary.
    raw = subprocess.check_output([
        "ffmpeg", "-xerror", "-v", "error", "-nostdin", "-i", str(file), "-vf", "scale=160:90",
        "-pix_fmt", "gray", "-fps_mode", "passthrough", "-f", "rawvideo", "pipe:1"
    ])
    stride = 160 * 90
    assert len(raw) == count * stride
    frames = [raw[i:i + stride] for i in range(0, len(raw), stride)]
    assert all(max(frame) - min(frame) > 46 for frame in frames), "An empty frame was decoded"
    changes = [sum(abs(x - y) for x, y in zip(a, b)) / stride for a, b in zip(frames[-1:] + frames[:-1], frames)]
    assert changes[0] <= max(0.35, median(changes) * 2.5), "Loop boundary differs too much"
    print(f"{filename}  {width}×{height}  {fps} fps  {count} frames  12 s  {file.stat().st_size:,} bytes  "
          f"mean luma difference (seam / median) {changes[0]:.3f} / {median(changes):.3f}")


if __name__ == "__main__":
    inspect("Wheat.mp4", "h264", 1920, 1080, 720, 60)
    inspect("Wheat.gif", "gif", 960, 540, 300, 25)
    inspect("Wheat-small.gif", "gif", 384, 128, 300, 25)

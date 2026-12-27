#!/usr/bin/env python3
"""Check the DoudouPlay archive, every preview and every decoded frame offline."""
import json
from pathlib import Path
import plistlib
import struct
import subprocess
import sys

sys.dont_write_bytecode = True
from check_redcollar import check, receipt, verify_zip, decode, video

PRODUCT = "DoudouPlay"
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "dist" / PRODUCT
QA = ROOT / ".qa" / "tennis"
MOVIES = {
    ".mp4": ("h264", 1920, 1080, 60, 18),
    ".gif": ("gif", 960, 540, 25, 18),
    "-small.gif": ("gif", 384, 128, 25, 18),
    "-gait.mp4": ("h264", 1920, 1080, 30, 19.2),
    "-gait.gif": ("gif", 864, 486, 25, 19.2),
}


def compact_counts(path):
    # Check the quantised, GIF-composited frames, not just the source 3D pixels.
    process = subprocess.Popen([
        "ffmpeg", "-v", "error", "-xerror", "-nostdin", "-i", str(path),
        "-map", "0:v:0", "-pix_fmt", "rgb24", "-fps_mode", "passthrough",
        "-f", "rawvideo", "pipe:1"
    ], stdout=subprocess.PIPE)
    frames = 0
    red = green = dark = 384 * 128
    with process:
        while True:
            rgb = process.stdout.read(384 * 128 * 3)
            if not rgb:
                break
            check(len(rgb) == 384*128*3, "Partial compact frame")
            frames += 1
            reds = greens = blacks = 0
            for r, g, b in zip(rgb[::3], rgb[1::3], rgb[2::3]):
                if g > 113 and g > r+12 and g > b+71:
                    greens += 1
                if r > 87 and r > g+60 and r > b+60:
                    reds += 1
                if b < 109 and r < 109 and g < 109:
                    blacks += 1
            red, green, dark = min(red, reds), min(green, greens), min(dark, blacks)
    check(process.returncode == 0 and frames == 450, "Compact playback failed")
    check(red > 0 and green > 0 and dark > 70, "Lost collar, tennis ball or dark coat")
    return dict(min_collar=red, min_green=green, min_coat=dark)


def main():
    result = {}
    for shot in ("gait", "catch", "pounce", "aim"):
        path = OUT / f"{PRODUCT}-{shot}.png"
        expected = (1600, 1440) if shot == "catch" else (1920, 1080)
        with path.open("rb") as stream:
            header = stream.read(24)
        check(header[:8] == b"\x89PNG\r\n\x1a\n" and header[12:16] == b"IHDR", path.name)
        check(struct.unpack(">II", header[16:24]) == expected, f"Bad resolution {path.name}")
        result[path.name] = dict(**receipt(path), size=expected, **decode(path, 1, (160, 90)))
    for suffix, settings in MOVIES.items():
        path = OUT / (PRODUCT+suffix)
        result[path.name] = dict(**receipt(path), **video(path, *settings))
        result[path.name]["decoded"] = int(result[path.name]["decoded"])
        if suffix == "-small.gif":
            result[path.name].update(compact_counts(path))
    path = OUT / f"{PRODUCT}-app.zip"
    app = OUT / f"{PRODUCT}.app"
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    check(info["CFBundleShortVersionString"] == "3.0" and info["CFBundleDisplayName"] == "豆豆",
          "Wrong title or version")
    result[path.name] = dict(**receipt(path), **verify_zip(path, PRODUCT))
    for log in ("launch.log", "unpacked-launch.log"):
        check("豆豆 Metal frame completed" in (QA / log).read_text(), "Missing drawable receipt")
    check(len(set(item["sha256"] for item in result.values())) == len(result), "Duplicate file")
    check({p.name for p in OUT.iterdir() if not p.name.startswith(".")} == set(result) | {app.name},
          "Unexpected contents in delivery folder")
    (QA / "validation.json").write_text(json.dumps(result, indent=2) + "\n")
    for name, item in result.items():
        print(name, " ".join(f"{k}={v}" for k, v in item.items() if k != "sha256"))
    print(f"Verified {len(result)} files and {sum(v.get('decoded', 0) for v in result.values())} frames")


if __name__ == "__main__":
    main()

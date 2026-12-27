#!/usr/bin/env python3
"""Verify the local RedCollar package, every image, and every encoded frame."""
from fractions import Fraction
import hashlib
import json
import plistlib
from pathlib import Path
import statistics
import struct
import subprocess
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
PICTURES = {
    "front": (1600, 1440), "side": (1600, 1440), "glance": (1600, 1440),
    "three": (1600, 1440), "chest": (1200, 1520), "full": (2048, 1360),
    "rest": (2048, 1440), "sit": (1440, 1824), "views": (2008, 2548),
}
VIDEOS = {
    "RedCollar.mp4": ("h264", 1920, 1080, 60, 15),
    "RedCollar.gif": ("gif", 960, 540, 25, 15),
    "RedCollar-small.gif": ("gif", 384, 128, 25, 12),
}


def check(value, diagnostic):
    if not value:
        raise ValueError(diagnostic)


def receipt(path):
    size = path.stat().st_size
    check(0 < size < 50_000_000, f"{path.name} outside size limit")
    return {"bytes": size, "sha256": hashlib.sha256(path.read_bytes()).hexdigest()}


def decode(path, count, reduced):
    width, height = reduced
    data = subprocess.check_output([
        "ffmpeg", "-v", "error", "-xerror", "-nostdin", "-i", str(path),
        "-map", "0:v:0", "-vf", f"scale={width}:{height}:flags=area",
        "-pix_fmt", "gray", "-fps_mode", "passthrough", "-f", "rawvideo", "pipe:1"
    ])
    length = width * height
    check(len(data) == count * length, f"Decoder returned unexpected byte count for {path.name}")
    images = [data[p:p+length] for p in range(0, len(data), length)]
    min_contrast = min(max(img)-min(img) for img in images)
    check(min_contrast > 95, f"Low-contrast or empty frame in {path.name}")
    if count == 1:
        return {"decoded": 1, "contrast": min_contrast}

    def difference(a, b):
        return sum(abs(y-x) for x, y in zip(a, b)) / length

    changes = [difference(a, b) for a, b in zip(images, images[1:])]
    seam = difference(images[-1], images[0])
    median = statistics.median(changes)
    check(max(changes) > 0.7 and len(set(images)) > count * 0.5, f"Still sequence {path.name}")
    check(seam < max(1.0, 3 * median), f"Large jump at the loop in {path.name}")
    return {"decoded": count, "minimum_contrast": min_contrast,
            "mean_abs_delta_median": round(median, 3),
            "mean_abs_delta_peak": round(max(changes), 3),
            "peak_after_frame": changes.index(max(changes)),
            "mean_abs_delta_at_loop": round(seam, 3)}


def video(path, codec, width, height, rate, seconds):
    info = json.loads(subprocess.check_output([
        "ffprobe", "-v", "error", "-show_streams", "-show_format", "-count_frames",
        "-of", "json", str(path)
    ]))
    streams = info["streams"]
    check(len(streams) == 1 and streams[0]["codec_type"] == "video",
          f"Expected one video stream and no sound in {path.name}")
    s = streams[0]
    check((s["codec_name"], s["width"], s["height"]) == (codec, width, height), path.name)
    check(int(s["nb_read_frames"]) == seconds * rate, f"Frame count mismatch in {path.name}")
    check(Fraction(s["avg_frame_rate"]) == rate, f"Frame rate mismatch in {path.name}")
    check(abs(float(info["format"]["duration"]) - seconds) < 0.002, f"Duration mismatch in {path.name}")
    if codec == "h264":
        check(s["pix_fmt"] == "yuv420p" and s["color_space"] == "bt709", "MP4 color format")
        media = path.read_bytes()
        check(0 < media.find(b"moov") < media.find(b"mdat"), "Missing fast start index")
    else:
        check(b"NETSCAPE2.0\x03\x01\x00\x00" in path.read_bytes(), "Missing infinite GIF loop")
    reduced = {384: (192, 64), 736: (128, 160)}.get(width, (160, 90))
    return dict(codec=codec, width=width, height=height, seconds=seconds, fps=rate,
                audio_streams=0, **decode(path, seconds * rate, reduced))


def verify_zip(path, product):
    folder = path.parent
    resources = "Contents/Resources/"
    bundle = resources + "Wheat_RedCollarKit.bundle/Contents/"
    expected = {
        "Contents/Info.plist", "Contents/_CodeSignature/CodeResources",
        f"Contents/MacOS/{product}", resources + f"{product}.icns",
        bundle + "Info.plist", bundle + "Resources/Portrait.metal",
    }
    app = folder / f"{product}.app"
    with ZipFile(path) as archive:
        check(archive.testzip() is None, "Corrupt archive")
        files = [x.filename for x in archive.infolist() if not x.is_dir()]
        check(sorted(files) == sorted(app.name + "/" + f for f in expected), "Unexpected archive entries")
        for file in files:
            data = archive.read(file)
            check(data == (folder / file).read_bytes(), f"Archive differs at {file}")
            for private in [b"agent-session-attachments", b"Downloads/IMG_", b".MOV", b".jpg"]:
                check(private not in data, f"Reference path in {file}")
        info = plistlib.loads(archive.read(app.name + "/Contents/Info.plist"))
        check(info["CFBundleIdentifier"] == "local.dogcursor." + product, "Wrong application")
        if product == "Doudou":
            check(info["CFBundleDisplayName"] == "豆豆" and info["CFBundleShortVersionString"] == "2.0",
                  "Unexpected Doudou identity or version")
    binary = app / "Contents/MacOS" / product
    arch = subprocess.check_output(["lipo", "-archs", str(binary)], text=True).strip()
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    return {"archive_files": len(files), "architecture": arch,
            "minimum_macos": info["LSMinimumSystemVersion"], "same_as_bundle": True}


def main(product="RedCollar"):
    out = ROOT / "dist" / product
    qa = ROOT / ".qa" / ("doudou" if product == "Doudou" else "portrait")
    pictures = dict(PICTURES)
    videos = dict(VIDEOS)
    if product == "Doudou":
        pictures.update(compare=(2054, 2608), hello=(1440, 1824), listen=(1440, 1824), smile=(1600, 1440))
        videos = {
            "Doudou.mp4": ("h264", 1920, 1080, 60, 19),
            "Doudou.gif": ("gif", 960, 540, 25, 19),
            "Doudou-small.gif": ("gif", 384, 128, 25, 12),
            "Doudou-paw.gif": ("gif", 736, 920, 25, 4),
        }
    result = {}
    for view, dimensions in pictures.items():
        p = out / f"{product}-{view}.png"
        with p.open("rb") as file:
            header = file.read(24)
        check(header[:8] == b"\x89PNG\r\n\x1a\n" and header[12:16] == b"IHDR", p.name)
        check(struct.unpack(">II", header[16:24]) == dimensions, f"Bad resolution {p.name}")
        result[p.name] = dict(**receipt(p), size=dimensions, **decode(p, 1, (180, 160)))
    check(len(set(v["sha256"] for v in result.values())) == len(pictures), "Duplicate views")
    for name, definition in videos.items():
        p = out / name
        result[name] = dict(**receipt(p), **video(p, *definition))
    p = out / f"{product}-app.zip"
    result[p.name] = dict(**receipt(p), **verify_zip(p, product))
    if product == "Doudou":
        check({p.name for p in out.iterdir() if not p.name.startswith(".")} == set(result) | {"Doudou.app"},
              "Unexpected file in Doudou deliveries")
    qa.mkdir(parents=True, exist_ok=True)
    (qa / "validation.json").write_text(json.dumps(result, indent=2) + "\n")
    for name, facts in result.items():
        details = " ".join(f"{k}={v}" for k, v in facts.items() if k != "sha256")
        print(f"{name} {details}")
    print(f"Verified {len(result)} deliverables")


if __name__ == "__main__":
    main()

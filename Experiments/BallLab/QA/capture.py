#!/usr/bin/env python3
"""Idle local console only. No input generation. No screenshot outside the guarded test board."""
import hashlib
import json
import os
from pathlib import Path
import select
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import time
import zlib

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from verify import ROOT, QA
BUILD = QA / "build"
MODE = sys.argv[1] if len(sys.argv) == 2 else ""
assert MODE in ("expiry", "crash", "pause", "stall", "surface")
START = time.monotonic()
PROCS = []
LOG = []


def log(message):
    line = f"{time.monotonic() - START:.4f} {message}"
    print(line, flush=True)
    LOG.append(line)


def launch(name, *args):
    exe = BUILD / f"{name}.app/Contents/MacOS/{name}"
    p = subprocess.Popen([exe, *args], stdin=subprocess.PIPE, stdout=subprocess.PIPE, bufsize=0)
    PROCS.append(p)
    return p


def line(p, expected, timeout=2.0):
    if not select.select([p.stdout], [], [], timeout)[0]:
        raise RuntimeError(f"Timeout waiting for {expected}")
    value = p.stdout.readline().decode().strip()
    log(value)
    if not value.startswith(expected):
        raise RuntimeError(f"Expected {expected}, got {value}")
    return value.split()


def send(p, data):
    assert p.poll() is None
    p.stdin.write(data)


def cleanup():
    for p in PROCS:
        if p.poll() is None:
            try:
                p.send_signal(signal.SIGCONT)
                send(p, b"q")
                p.wait(timeout=2)
            except (OSError, subprocess.TimeoutExpired, AssertionError):
                if p.poll() is None:
                    p.kill()
                    p.wait(timeout=2)


def raw(path, width, height):
    # Lossless serialization of ScreenCaptureKit's RGB channels, no drawing.
    source = path.read_bytes()
    assert len(source) == width * height * 4
    data = bytearray(width * height * 3)
    data[0::3], data[1::3], data[2::3] = source[2::4], source[1::4], source[0::4]
    def chunk(key, value):
        return struct.pack(">I", len(value)) + key + value + struct.pack(">I", zlib.crc32(key + value))
    header = struct.pack(">2I5B", width, height, 8, 2, 0, 0, 0)
    buf = b"".join(b"\0" + data[i:i + 3 * width] for i in range(0, len(data), width * 3))
    path.with_suffix(".png").write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(buf)) + chunk(b"IEND", b""))
    return data


def capture(tmp):
    host = launch("DoudouBallLab", "host")
    assert int(line(host, "READY", 65)[1]) == host.pid
    board = launch("WhiteBoard", "board", str(host.pid), str(tmp))
    info = line(board, "BOARD", 18)
    assert int(info[1]) == board.pid and host.pid != board.pid
    roi = info[3]
    x, y = map(float, info[4:6])
    _, _, width, height = map(int, roi.split(","))
    assert 0 <= x < width and 0 <= y < height and width <= 330 and height <= 204
    line(board, "FILTER 2", 24)
    line(board, "ACTIVE cursor=true", 15)
    line(board, "ACTIVE cursor=false", 15)
    line(board, "BOARDLIVE", 1)
    line(board, "STREAMS", 2)
    time.sleep(0.16)

    def shot(name):
        send(board, b"e" if name == "after" else name.encode()[:1])
        line(board, "PAIR " + name, 0.7)

    shot("before")
    if MODE == "surface":
        # Only the no-lease proof uses this command. No pointer movement, no
        # BallSession.begin(), no monitor, no helper and no prolonged trial.
        left, top = map(int, roi.split(",")[:2])
        send(host, b"m")
        carry = line(host, "CARRY", 1.1)
        assert {"noLease=true", "inside=true", "sameHit=true"} <= set(carry)
        time.sleep(0.16)
        shot("during")
        send(host, b"r")
        release = line(host, "RETURN", 0.45)
        assert {"noLease=true", "inside=true", "sameHit=true", "noDraw=true"} <= set(release)
        time.sleep(0.16)
        shot("returned")
        send(host, b"q")
        line(host, "END unchanged=true front=true")
        time.sleep(0.16)
        shot("after")
        send(board, b"q")
        line(board, "END unchanged=true front=true")
        cleanup()
        def local(row, i):
            return [float(row[i])-left, float(row[i+1])-top]
        return dict(mode=MODE, rect=[width, height], board=board.pid, host=host.pid, noLease=True,
                    sight=local(carry,1), toy=local(carry,3), returned=local(release,1))
    time.sleep(0.32)
    send(host, b"a")
    line(host, "STAGED", 0.6)
    live = line(host, "LIVE", 1.5)
    assert {"centered=true", "passThrough=true", "sameHit=true", "active=false", "visible=true"} <= set(live)
    assert int(live[1]) not in (board.pid, host.pid) and int(live[1]) > 1
    time.sleep(0.10)
    shot("during")
    moment = time.monotonic()
    if MODE == "crash":
        log(f"SIGKILL host {host.pid}")
        host.kill()
        assert host.wait(timeout=0.6) == -signal.SIGKILL
    elif MODE == "stall":
        log(f"SIGSTOP host {host.pid}")
        host.send_signal(signal.SIGSTOP)
        time.sleep(0.44)
        shot("while-stalled")
        host.send_signal(signal.SIGCONT)
        line(host, "STOP", 0.8)
    else:
        if MODE == "pause":
            send(host, b"s")
        stopped = line(host, "STOP", 1.5)
        assert stopped[1] == ("user" if MODE == "pause" else "ended")
    time.sleep(0.32 if MODE == "expiry" else 0.13)
    shot("after")
    restore_observed_ms = round(1000 * (time.monotonic() - moment))
    if MODE != "crash":
        send(host, b"q")
        line(host, "END unchanged=true front=true")
    send(board, b"q")
    line(board, "END unchanged=true front=true")
    cleanup()
    helper = int(live[1])
    try:
        os.kill(helper, 0)
    except ProcessLookupError:
        pass
    else:
        raise RuntimeError("Helper still present")
    guard = BUILD / "DoudouBallLab.app/Contents/Helpers/PointerGuard"
    return dict(mode=MODE, rect=[width, height], hotspot=[x, y], host=host.pid, board=board.pid, guardian=helper,
                guardSHA256=hashlib.sha256(guard.read_bytes()).hexdigest(),
                actionThroughAfterCaptureMs=restore_observed_ms)


def assess_surface(tmp, result):
    w, h = result["rect"]
    frames = {p.stem: raw(p, w, h) for p in tmp.glob("*.bgra")}
    assert frames["before"] == frames["after"] and min(frames["before-clean"]) > 245
    assert frames["before-clean"] == frames["after-clean"]
    for name, ref in [("during", "toy"), ("returned", "returned")]:
        pixels = frames[name + "-clean"]
        x, y = result[ref]
        cx, cy = result["sight"]
        green, red, sight, border = [], 0, 0, 0
        for i in range(w*h):
            r, g, b = pixels[i*3:i*3+3]
            u, v = i%w + 0.5, i//w + 0.5
            if g > 85 and g-r > 13 and g-b > 40:
                green.append([u, v])
            if r > 110 and r > 2*g and r > 2*b:
                red += 1
            if abs(u-cx) < 10 and abs(v-cy) < 10 and max(r,g,b) < 135:
                sight += 1
            if min(u, v, w-u, h-v) < 1 and min(r,g,b) < 230:
                border += 1
        error = max((((u-x)**2+(v-y)**2)**0.5 for u,v in green), default=0)
        result[name + "Pixels"] = dict(green=len(green), red=red, darkAtHotspot=sight,
                                        maxGreenRadius=round(error, 3), border=border)
    result["sha256"] = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(tmp.glob("*.png"))}
    dest = QA / "proof" / f"surface-{time.time_ns()}"
    dest.mkdir(mode=0o700, parents=True)
    for path in tmp.glob("*.png"):
        shutil.copyfile(path, dest / path.name)
    log(json.dumps(result))
    (dest / "proof.json").write_text(json.dumps(result, indent=2) + "\n")
    (dest / "run.log").write_text("\n".join(LOG) + "\n")
    log("Evidence " + str(dest))
    before, after = result["duringPixels"], result["returnedPixels"]
    assert before["green"] > 25 and after["green"] > 120
    assert before["darkAtHotspot"] > 8 and after["darkAtHotspot"] < before["darkAtHotspot"] - 8
    assert before["maxGreenRadius"] < 8 and after["maxGreenRadius"] < 12
    assert before["border"] == after["border"] == 0
    assert before["red"] > 10 and after["red"] > 10
    if (tmp / "times.json").exists():
        export_video(tmp, dest, w, h)


def assess(tmp, result):
    w, h = result["rect"]
    x, y = result["hotspot"]
    pixels = {p.stem: raw(p, w, h) for p in tmp.glob("*.bgra")}
    assert all(len(image) == w * h * 3 for image in pixels.values())
    assert min(pixels["before-clean"]) > 245 and min(pixels["after-clean"]) > 245, "Expected blank white board"
    indices = [3 * (j * w + i) for i in range(w) for j in range(h)
               if -18 <= i - x <= 24 and -18 <= j - y <= 31]

    def delta(a, b):
        return sum(max(abs(pixels[a][i + c] - pixels[b][i + c]) for c in range(3)) > 10 for i in indices)

    def grass(a):
        count = 0
        for i in indices:
            r, g, b = pixels[a][i:i + 3]
            count += g > 105 and g - r > 12 and g - b > 54
        return count

    result["cursorChangedPixels"] = {a: delta(a, a + "-clean") for a in ("before", "during", "after")}
    result["ballGreenPixels"] = {a: grass(a) for a in ("before", "staged", "during", "after")}
    result["beforeAfterDelta"] = delta("before", "after")
    result["samePixelsRaw"] = pixels["before"] == pixels["after"]
    result["stagedWithCursorDelta"] = delta("staged", "during")
    if "while-stalled" in pixels:
        result["stalledDelta"] = delta("while-stalled", "during")
    result["sha256"] = {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(tmp.glob("*.png"))}
    log(json.dumps(result, ensure_ascii=False))
    dest = QA / "proof" / f"{MODE}-{time.time_ns()}"
    dest.mkdir(mode=0o700, parents=True)
    for path in tmp.glob("*.png"):
        shutil.copyfile(path, dest / path.name)
    (dest / "proof.json").write_text(json.dumps(result, indent=2) + "\n")
    (dest / "run.log").write_text("\n".join(LOG) + "\n")
    log("Evidence " + str(dest))
    counts = result["cursorChangedPixels"]
    assert counts["before"] > 20 and counts["during"] == 0 and counts["after"] > 20
    assert result["beforeAfterDelta"] == 0
    assert result["ballGreenPixels"]["during"] >= 45
    assert result["ballGreenPixels"]["before"] == result["ballGreenPixels"]["after"] == 0
    if MODE == "stall":
        assert result["stalledDelta"] > 20
    if (tmp / "times.json").exists():
        export_video(tmp, dest, w, h)


def export_video(tmp, dest, w, h):
    # Resample the actual cursor-inclusive capture by timestamp. No animation,
    # fabricated glyph, overlay, sound, or simulated mouse path.
    import bisect
    times = json.loads((tmp / "times.json").read_text())
    frames = (tmp / "frames.raw").read_bytes()
    frame_size = w * h * 4
    assert len(frames) == len(times) * frame_size and times == sorted(times)
    count = round(times[-1] * 30) + 1
    out = dest / "system-pointer.mp4"
    args = ["ffmpeg", "-nostdin", "-hide_banner", "-loglevel", "error", "-threads", "1", "-f", "rawvideo",
            "-pix_fmt", "bgra", "-s:v", f"{w}x{h}", "-r", "30", "-i", "-", "-map_metadata", "-1", "-an",
            "-vf", "pad=ceil(iw/2)*2:ceil(ih/2)*2:0:0:white",
            "-c:v", "libx264", "-threads", "1", "-crf", "10", "-pix_fmt", "yuv420p", "-movflags", "+faststart", str(out)]
    with subprocess.Popen(args, stdin=subprocess.PIPE) as writer:
        for index in range(count):
            chosen = bisect.bisect_right(times, index / 30) - 1
            writer.stdin.write(frames[chosen*frame_size:(chosen+1)*frame_size])
    assert writer.returncode == 0
    (dest / "capture-times.json").write_text(json.dumps(times))
    log(f"system-pointer.mp4 sampled {len(times)} live frames into {count} frames at 30 fps")


if __name__ == "__main__":
    os.umask(0o077)
    with tempfile.TemporaryDirectory(dir=QA, prefix="isolated-") as name:
        directory = Path(name)
        try:
            summary = capture(directory)
        finally:
            cleanup()
        if MODE == "surface":
            assess_surface(directory, summary)
        else:
            assess(directory, summary)

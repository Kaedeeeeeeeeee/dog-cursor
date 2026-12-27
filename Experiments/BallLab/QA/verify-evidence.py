"""Offline verification of the four signed-guardian runs. Never launches a GUI."""
import hashlib
import itertools
import json
from pathlib import Path
import subprocess
import zipfile
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from verify import ROOT, OUT, QA as LAB, VERSION
LOGS = LAB / "logs"
ARCHIVE = OUT / f"Doudou-Ball-Lab-{VERSION}-arm64.zip"


def digest(data):
    return hashlib.sha256(data).hexdigest()


def decoded(path):
    return subprocess.check_output(["ffmpeg", "-v", "error", "-threads", "1", "-i", path,
                                    "-pix_fmt", "rgb24", "-f", "rawvideo", "-"])


def verify_capture(folder, guard):
    record = json.loads((folder / "proof.json").read_text())
    log = (folder / "run.log").read_text()
    assert record["guardSHA256"] == guard
    assert len({record["board"], record["host"], record["guardian"]}) == 3
    assert "centered=true passThrough=true sameHit=true active=false visible=true" in log
    assert "END unchanged=true front=true" in log
    assert "2 apps only, 2 streams, system cursor on/off, no audio" in log
    for name, expected in record["sha256"].items():
        assert digest((folder / name).read_bytes()) == expected
    frames = {f.stem: decoded(f) for f in folder.glob("*.png")}
    assert frames["before"] == frames["after"]
    assert frames["before-clean"] == frames["after-clean"]
    assert min(frames["before-clean"]) > 245
    x, y = record["hotspot"]
    width, height = record["rect"]
    near = [3 * (v * width + u) for v in range(height) for u in range(width)
            if -18 <= u - x <= 24 and -18 <= v - y <= 31]

    def changes(name):
        a, b = frames[name], frames[name + "-clean"]
        return sum(any(abs(a[k + j] - b[k + j]) > 10 for j in (0, 1, 2)) for k in near)

    counts = {name: changes(name) for name in ["before", "during", "after"]}
    assert counts == record["cursorChangedPixels"]
    assert counts["before"] == counts["after"] > 20 and counts["during"] == 0
    assert record["ballGreenPixels"]["during"] >= 120
    if record["mode"] == "stall":
        assert changes("while-stalled") > 20 and "noHeartbeat" in log
    if record["mode"] == "crash":
        assert f'SIGKILL host {record["host"]}' in log
    movie = folder / "system-pointer.mp4"
    media = json.loads(subprocess.check_output(["ffprobe", "-v", "error", "-show_streams",
                                               "-of", "json", movie]))["streams"]
    assert len(media) == 1 and media[0]["codec_name"] == "h264"
    raw = decoded(movie)
    size = width * height * 3
    assert len(raw) % size == 0 and len(raw) // size == int(media[0]["nb_frames"])
    labels = []
    for t in range(0, len(raw), size):
        frame = raw[t:t+size]
        dark = 0
        green = 0
        for pos in near:
            r, g, b = frame[pos:pos+3]
            dark += max(r, g, b) < 75 and max(r, g, b) - min(r, g, b) < 20
            green += g > 100 and g-r > 12 and g-b > 45
        labels.append(("arrow" if dark > 10 else "") + ("ball" if green > 60 else ""))
    steps = [(kind, len(list(group))) for kind, group in itertools.groupby(labels)]
    assert labels[0] == "arrow" and labels[-1] == "arrow" and "ball" in labels and "arrowball" in labels
    return {"folder": folder.name, "sameRawBeforeAfter": True, "cursorPixels": counts,
            "framesDecoded": len(labels), "sequence": steps}


with zipfile.ZipFile(ARCHIVE) as archive:
    guard = digest(archive.read("Doudou Ball Lab.app/Contents/Helpers/PointerGuard"))
result = {"archiveHash": digest(ARCHIVE.read_bytes()), "guardHash": guard, "runs": {}}
for mode in ["expiry", "pause", "crash", "stall"]:
    logs = (LOGS / ("signed-" + mode + ".log")).read_text()
    directory = Path(next(line.split(" Evidence ")[1] for line in logs.splitlines() if " Evidence " in line))
    assert directory.parent == LAB / "proof"
    result["runs"][mode] = verify_capture(directory, guard)
    if mode == "expiry":
        assert (directory / "system-pointer.mp4").read_bytes() == (OUT / "Doudou-Ball-Lab-live.mp4").read_bytes()
        assert (directory / "during.png").read_bytes() == (OUT / "网球与豆豆原始帧.png").read_bytes()
print(json.dumps(result, indent=2))

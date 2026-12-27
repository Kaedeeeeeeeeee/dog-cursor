#!/usr/bin/env python3
"""Inspect only the dedicated product and reject any accidental extra payload."""
from pathlib import Path
import hashlib
import json
import plistlib
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "script"))
from doudou_signing import team_id

INFO = plistlib.loads(Path(__file__).with_name("Info.plist").read_bytes())
VERSION = INFO["CFBundleShortVersionString"]
RELEASE = VERSION + "-" + INFO["CFBundleVersion"]
QA = ROOT / ".qa" / ("ball-lab-" + RELEASE)
OUT = ROOT / "dist/DoudouBallLab" / RELEASE
PRODUCT = "Doudou Ball Lab.app"
EXEC = "Contents/MacOS/DoudouBallLab"
GUARD = "Contents/Helpers/PointerGuard"
KIT = "Contents/Resources/Wheat_RedCollarKit.bundle/Contents/"
PLIST = "Contents/Info.plist"
FILES = {
    EXEC, GUARD, PLIST, "Contents/Resources/BallLab.icns", KIT + "Info.plist",
    KIT + "Resources/Portrait.metal", "Contents/_CodeSignature/CodeResources",
}
PRIVATE = [b"CGSMainConnectionID", b"_CGSDefaultConnection", b"CGSSetConnectionProperty",
           b"SetsCursorInBackground", b"CGCursorIsVisible", b"CGDisplayHideCursor", b"CGDisplayShowCursor"]
BANNED = [b"CGEventPost", b"CGEventTapCreate", b"CGWarpMouseCursorPosition", b"CGDisplayMoveCursorToPoint",
          b"CGAssociateMouseAndMouseCursorPosition", b"CGSRegisterCursor", b"CGRequestScreenCaptureAccess",
          b"SCStreamConfiguration", b"AXIsProcessTrustedWithOptions", b"SMAppService",
          b"Isolated.swift", b"WhiteBoard", b"RealCapture", b"/.qa/desktop-v2/refs/"]


def run(*args):
    return subprocess.check_output(args, text=True, stderr=subprocess.STDOUT)


def require(condition, note):
    if not condition:
        raise SystemExit("FAILED " + note)


def signature(path, identifier):
    run("codesign", "--verify", "--strict", "--deep", path)
    details = run("codesign", "-dvvv", path)
    for part in ("Identifier=" + identifier + "\n", "Authority=Developer ID Application: ",
                 "TeamIdentifier=" + team_id() + "\n", "(runtime)", "Timestamp="):
        require(part in details, f"{path.name} missing {part}")
    return next(s.split("=")[1] for s in details.splitlines() if s.startswith("CDHash="))


def verify(path):
    require(path.stat().st_size < 50_000_000, "archive too large")
    files = FILES | ({"Contents/CodeResources"} if "--gatekeeper" in sys.argv else set())
    with zipfile.ZipFile(path) as z:
        names = [i.filename for i in z.infolist() if not i.is_dir()]
        require(len(names) == len(files), "unexpected file count " + repr(names))
        require(set(names) == {PRODUCT + "/" + name for name in files}, "file manifest " + repr(names))
        require(z.testzip() is None, "ZIP checksum")
        for info in z.infolist():
            require(".." not in Path(info.filename).parts and not info.filename.startswith("/"), "archive paths")
            require((info.external_attr >> 16) & 0o170000 != 0o120000, "symbolic link")
    QA.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=QA, prefix="unpack-") as directory:
        run("ditto", "-x", "-k", path, directory)
        app = Path(directory) / PRODUCT
        require({str(p.relative_to(app)) for p in app.rglob("*") if p.is_file()} == files, "unpacked manifest")
        source = path.parent / PRODUCT
        if source.exists():
            run("diff", "-rq", source, app)
        info = plistlib.loads((app / PLIST).read_bytes())
        require(info["CFBundleShortVersionString"] == VERSION
                and info["CFBundleVersion"] == INFO["CFBundleVersion"], "release version mismatch")
        require(info["CFBundleIdentifier"] == "com.kaede.doudouballlab" and info["LSUIElement"]
                and info["CFBundleExecutable"] == "DoudouBallLab" and info["LSMinimumSystemVersion"] == "14.0",
                "bundle metadata")
        cdhash = signature(app, info["CFBundleIdentifier"])
        guard_hash = signature(app / GUARD, info["CFBundleIdentifier"] + ".guard")
        for binary in (EXEC, GUARD):
            require(run("lipo", "-archs", app / binary).strip() == "arm64", "Apple Silicon")
            require("minos 14.0" in run("vtool", "-show-build", app / binary), "macOS requirement")
            data = (app / binary).read_bytes()
            require(all(token not in data for token in BANNED), binary + " event injection, QA or screen capture")
            require(all((token in data) == (binary == GUARD) for token in PRIVATE), binary + " cursor SPI boundary")
        require((app / (KIT + "Resources/Portrait.metal")).read_bytes()
                == (ROOT / "Sources/RedCollarKit/Portrait.metal").read_bytes(), "renderer mismatch")
        if "--gatekeeper" in sys.argv:
            run("xcrun", "stapler", "validate", app)
            result = run("spctl", "-a", "-vv", "-t", "execute", app)
            require("accepted" in result and "Notarized Developer ID" in result, result)
            print(result.strip())
        print(json.dumps(dict(name=path.name, bytes=path.stat().st_size, sha256=hashlib.sha256(path.read_bytes()).hexdigest(),
                              bundle=info["CFBundleIdentifier"], version=info["CFBundleShortVersionString"],
                              build=info["CFBundleVersion"], appCDHash=cdhash, guardCDHash=guard_hash, arm64=True,
                              files=sorted(files), equalToApp=source.exists(), gatekeeperChecked="--gatekeeper" in sys.argv),
                         ensure_ascii=False, indent=2))


if __name__ == "__main__":
    verify(Path(sys.argv[1]).resolve())

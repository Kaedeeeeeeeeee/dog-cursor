#!/usr/bin/env python3
"""Verify the desktop build and its previews offline. Never install or upload."""
import argparse
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from check_redcollar import check, decode, receipt, verify_zip, video
from doudou_signing import team_id

ROOT = Path(__file__).resolve().parents[1]
PRODUCT = "DoudouCursor"
OUT = ROOT / "dist" / PRODUCT
QA = ROOT / ".qa" / "desktop-v2"


def output(*args):
    return subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.PIPE, check=True).stdout


def verify_agent(app, identifier, internal=False):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    check(info["CFBundleIdentifier"] == identifier and info["LSUIElement"] is True, "Unexpected agent")
    check(info["CFBundleDisplayName"] == "Doudou Cursor", "Unexpected display name")
    check(info["LSMinimumSystemVersion"] == "14.0", "Unexpected minimum OS")
    output("codesign", "--verify", "--deep", "--strict", app)
    signature = subprocess.run(["codesign", "-dvv", app], check=True, capture_output=True).stderr
    check(b"runtime)" in signature, "Missing hardened runtime")
    entitlements = plistlib.loads(output("codesign", "-d", "--entitlements", "-", "--xml", app))
    expected = {"com.apple.security.app-sandbox": True}
    if internal:
        check(info.get("TFInternalTestingOnly") is True, "Expected internal-only TestFlight export")
        check(b"Authority=Apple Distribution:" in signature, "Unexpected distribution identity")
        team = team_id()
        expected.update({"com.apple.application-identifier": team + "." + identifier,
                         "com.apple.developer.team-identifier": team})
        profile = plistlib.loads(output("security", "cms", "-D", "-i", app / "Contents/embedded.provisionprofile"))
        key = "com.apple.application-identifier"
        check(profile["Entitlements"][key] == expected[key], "Unexpected profile")
    check(entitlements == expected, "Unexpected entitlements")
    return {"bundle": identifier, "sandbox": True, "runtime": True, "agent": True,
            "version": info["CFBundleShortVersionString"], "build": info["CFBundleVersion"]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--testflight-pkg", type=Path, help="Optional internal export from archive_doudou_cursor.py")
    args = parser.parse_args()
    result = {}
    app = OUT / f"{PRODUCT}.app"
    path = OUT / f"{PRODUCT}-app.zip"
    local = verify_agent(app, "local.dogcursor.DoudouCursor")
    result[path.name] = dict(**receipt(path), **local, **verify_zip(path, PRODUCT))
    for log in ("launch.log", "unpacked-launch.log"):
        text = (QA / log).read_text()
        check("Desktop Metal frame completed" in text and "passThrough=true, centered=true, active=false" in text,
              f"Missing desktop receipt in {log}. Run script/desktop.sh --verify")
    for extension, settings in [("mp4", ("h264", 1440, 840, 30, 12)), ("gif", ("gif", 864, 504, 20, 12))]:
        path = OUT / f"{PRODUCT}-desktop.{extension}"
        result[path.name] = dict(**receipt(path), **video(path, *settings))
    path = OUT / f"{PRODUCT}-desktop.png"
    result[path.name] = dict(**receipt(path), **decode(path, 1, (180, 105)))
    path = OUT / f"{PRODUCT}-AppKit.mp4"
    if path.exists():
        # Optional real-time lab recording. Its endpoints need not loop.
        meta = json.loads(output("ffprobe", "-v", "error", "-show_streams", "-count_frames", "-of", "json", path))
        stream, = meta["streams"]
        check(stream["codec_type"] == "video" and stream["codec_name"] == "h264", "Unexpected recording")
        check(int(stream["nb_read_frames"]) == 330, "Incomplete recording")
        result[path.name] = dict(**receipt(path), decoded=330, audio_streams=0,
                                 width=stream["width"], height=stream["height"])
    if args.testflight_pkg:
        path = args.testflight_pkg.resolve()
        check(b"3rd Party Mac Developer Installer:" in output("pkgutil", "--check-signature", path),
              "Missing distribution installer signature")
        with tempfile.TemporaryDirectory() as tmp:
            payload = Path(tmp) / "expanded"
            output("pkgutil", "--expand-full", path, payload)
            signed, = payload.glob("*.pkg/Payload/*.app")
            tf = verify_agent(signed, "com.kaede.doudoucursor", internal=True)
            check(all(local[key] == tf[key] for key in ("version", "build")), "Local and TestFlight versions differ")
            result[path.name] = dict(**receipt(path), **tf, internal_only=True)
    (QA / "validation.json").write_text(json.dumps(result, indent=2) + "\n")
    print(f"Verified {len(result)} files and decoded {sum(x.get('decoded', 0) for x in result.values())} frames")


if __name__ == "__main__":
    main()

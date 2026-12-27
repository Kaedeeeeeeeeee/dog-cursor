#!/usr/bin/env python3
"""Export the internal-only macOS package without changing any local edition or uploading."""
import json
import os
import plistlib
import subprocess
import tempfile
from pathlib import Path

from doudou_signing import identity, team_id


ROOT = Path(__file__).resolve().parents[1]


def run(*args):
    subprocess.run(args, cwd=ROOT, check=True)


def build_icons(work):
    scratch = work / "swiftpm"
    run("swift", "build", "--scratch-path", scratch, "-c", "release", "--product", "RedCollarRender")
    assets = work / "Assets.xcassets"
    icons = assets / "AppIcon.appiconset"
    icons.mkdir(parents=True)
    original = icons / "icon-512@2x.png"
    run(scratch / "release/RedCollarRender", "--tennis", "--scale", "0.553", "--view", "icon",
        "--w", "1024", "--h", "1024", "--q", "2", "--out", original)
    info = {"author": "xcode", "version": 1}
    (assets / "Contents.json").write_text(json.dumps({"info": info}))
    images = []
    for pt in (16, 32, 128, 256, 512):
        for scale in (1, 2):
            image = icons / f"icon-{pt}@{scale}x.png"
            if image != original:
                run("sips", "-Z", str(pt * scale), original, "--out", image)
            images.append({"size": f"{pt}x{pt}", "scale": f"{scale}x", "idiom": "mac", "filename": image.name})
    (icons / "Contents.json").write_text(json.dumps({"info": info, "images": images}))


def verify_installer_permissions(bom):
    for item in subprocess.check_output(["lsbom", bom], text=True).splitlines():
        path, bits, *_ = item.split("\t")
        # Apple's BOM has a synthetic zero-mode root. It is not installed.
        if path == "." and bits == "0":
            continue
        mode = int(bits, 8)
        if not (mode & 0o004) or (mode & 0o170000 == 0o040000 and not mode & 0o001):
            raise SystemExit(f"Installer entry inaccessible to non-root users: {bits} {path}")


def main():
    # The workspace itself stays 0700 (mkdtemp), but Apple's installer
    # must be able to read the signature and profile as a normal user.
    # A restrictive inherited umask can yield a signed yet unusable PKG.
    os.umask(0o022)
    team = team_id()
    signing = identity("Apple Distribution", team)
    installer = identity("3rd Party Mac Developer Installer", team)
    (ROOT / ".qa").mkdir(exist_ok=True)
    work = Path(tempfile.mkdtemp(dir=ROOT / ".qa", prefix="doudou-cursor-"))
    print(f"Working in {work}", flush=True)
    build_icons(work)
    run("xcodegen", "generate", "--spec", ROOT / "script/doudou-cursor.yml",
        "--project-root", work, "--project", work)
    archive = work / "DoudouCursor.xcarchive"
    run("xcodebuild", "-project", work / "DoudouCursor.xcodeproj", "-scheme", "DoudouCursor",
        "-configuration", "Release", "-destination", "generic/platform=macOS",
        "-derivedDataPath", work / "DerivedData", "-archivePath", archive,
        f"DEVELOPMENT_TEAM={team}", "archive")
    options = work / "ExportOptions.plist"
    options.write_bytes(plistlib.dumps({
        "method": "app-store-connect", "destination": "export", "teamID": team,
        "signingStyle": "manual", "signingCertificate": signing, "installerSigningCertificate": installer,
        "provisioningProfiles": {"com.kaede.doudoucursor": "Doudou Cursor Mac App Store"},
        "manageAppVersionAndBuildNumber": False, "testFlightInternalTestingOnly": True,
        "uploadSymbols": False,
    }))
    run("xcodebuild", "-exportArchive", "-archivePath", archive, "-exportPath", work / "export",
        "-exportOptionsPlist", options)
    package = work / "export/Doudou Cursor.pkg"
    run("pkgutil", "--check-signature", package)
    run("pkgutil", "--expand-full", package, work / "expanded")
    bom, = (work / "expanded").glob("*.pkg/Bom")
    verify_installer_permissions(bom)
    app, = (work / "expanded").glob("*.pkg/Payload/*.app")
    run("codesign", "--verify", "--deep", "--strict", app)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if info.get("TFInternalTestingOnly") is not True or info["CFBundleIdentifier"] != "com.kaede.doudoucursor":
        raise SystemExit("Unexpected app or distribution audience")
    print(f"Internal TestFlight package {package}")


if __name__ == "__main__":
    main()

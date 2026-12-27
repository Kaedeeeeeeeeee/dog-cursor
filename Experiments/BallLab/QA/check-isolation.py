#!/usr/bin/env python3
from pathlib import Path
import argparse
import hashlib
import json
import plistlib
import sys
import tempfile

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from verify import ROOT, QA, PRIVATE, require, run

ORIGINAL = QA / "logs/original.sha256"
LOCAL = ROOT / "dist/DoudouCursor/DoudouCursor.app/Contents/MacOS/DoudouCursor"
scanned = []

parser = argparse.ArgumentParser(description="Check that BallLab stays out of the desktop and store builds.")
parser.add_argument("binary", nargs="?", type=Path, help="An additional desktop executable to scan")
scope = parser.add_mutually_exclusive_group()
scope.add_argument("--checkout", action="store_true", help="Scan source and optional binary without prior artifacts")
scope.add_argument("--store-root", type=Path, help="Directory containing DoudouCursor.xcarchive and export/")
args = parser.parse_args()


def matching_export():
    local = plistlib.loads((LOCAL.parents[1] / "Info.plist").read_bytes())
    candidates = []
    for work in (ROOT / ".qa").glob("doudou-cursor-*"):
        info = work / "DoudouCursor.xcarchive/Products/Applications/Doudou Cursor.app/Contents/Info.plist"
        if not info.is_file() or not (work / "export/Doudou Cursor.pkg").is_file():
            continue
        archived = plistlib.loads(info.read_bytes())
        if all(archived[k] == local[k] for k in ("CFBundleShortVersionString", "CFBundleVersion")):
            candidates.append(work)
    require(len(candidates) == 1, "Expected one matching export. Use --store-root to select it explicitly.")
    return candidates[0]


def scan(path):
    data = path.read_bytes()
    for token in PRIVATE:
        require(token not in data, f"forbidden {token!r} in {path}")
    scanned.append(path.name)


for path in [*sorted((ROOT / "Sources").rglob("*.swift")), *sorted((ROOT / "Sources").rglob("*.metal")),
             ROOT / "Package.swift", ROOT / "script/doudou-cursor.yml", ROOT / "script/archive_doudou_cursor.py"]:
    scan(path)
    require(b"Experiments/BallLab" not in path.read_bytes(), str(path))
source_count = len(scanned)
if args.binary:
    scan(args.binary)
if args.checkout:
    print(json.dumps(dict(sources=source_count, binaryScanned=bool(args.binary), archivesChecked=False)))
    sys.exit(0)

compared = 0
for line in ORIGINAL.read_text().splitlines():
    digest, name = line.split("  ", 1)
    path = ROOT / name
    require(hashlib.sha256(path.read_bytes()).hexdigest() == digest, "preexisting file changed: " + name)
    compared += 1
TF = args.store_root or matching_export()
PKG = TF / "export/Doudou Cursor.pkg"
ARCHIVE = TF / "DoudouCursor.xcarchive/Products/Applications/Doudou Cursor.app/Contents/MacOS/Doudou Cursor"
scan(LOCAL)
scan(ARCHIVE)
with tempfile.TemporaryDirectory(dir=QA, prefix="tf-scan-") as folder:
    unpacked = Path(folder) / "read-only"
    run("pkgutil", "--expand-full", PKG, unpacked)
    apps = list(unpacked.rglob("Doudou Cursor.app"))
    require(len(apps) == 1, "ambiguous internal app")
    run("codesign", "--verify", "--strict", "--deep", apps[0])
    product = apps[0] / "Contents/MacOS/Doudou Cursor"
    scan(product)
    # Export signs the executable again. Compare the linkage UUID and code
    # section independently of the embedded signature and export metadata.
    def identifier(p):
        return run("dwarfdump", "--uuid", p).split()[1]
    def text_digest(p):
        lines = run("otool", "-s", "__TEXT", "__text", p).splitlines()[2:]
        require(len(lines) > 50, "missing code section")
        return hashlib.sha256("\n".join(lines).encode()).hexdigest()
    require(identifier(product) == identifier(ARCHIVE), "different TestFlight UUID")
    require(text_digest(product) == text_digest(ARCHIVE), "different TestFlight code")
    print(json.dumps(dict(preserved=compared, sources=source_count, scannedTerms=[t.decode() for t in PRIVATE],
                          internalPKG=hashlib.sha256(PKG.read_bytes()).hexdigest(),
                          internalBinary=hashlib.sha256(product.read_bytes()).hexdigest(),
                          archiveBinary=hashlib.sha256(ARCHIVE.read_bytes()).hexdigest(),
                          uuid=identifier(product), textSectionMatch=True, localAndStoreBinariesClean=True), indent=2))

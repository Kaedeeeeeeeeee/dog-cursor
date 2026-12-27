#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
source Experiments/BallLab/QA/layout.sh
src="$pkg"
bin="$scratch/release"
lab="$qa/build"
mkdir -p "$lab"
swiftc -O -parse-as-library -target arm64-apple-macos14.0 -I "$bin" \
  "$bin"/{BallSafety,RedCollarKit,WheatKit}.o "$src"/Sources/BallLab/{Environment,Owner,Session,Surfaces}.swift \
  "$src/QA/Isolated.swift" "$src/QA/RealCapture.swift" "$src/QA/SurfaceProof.swift" -o "$lab/Isolated"
for name in DoudouBallLab WhiteBoard; do
  path="$lab/$name.app"
  mkdir -p "$path/Contents/"{MacOS,Resources,Helpers}
  install -m 755 "$lab/Isolated" "$path/Contents/MacOS/$name"
  if [[ "$name" == DoudouBallLab ]]; then
    ditto "$bin/Wheat_RedCollarKit.bundle" "$path/Contents/Resources/Wheat_RedCollarKit.bundle"
    if [[ -n "${1:-}" ]]; then
      codesign --verify --deep --strict "$1"
      install -m755 "$1/Contents/Helpers/PointerGuard" "$path/Contents/Helpers/PointerGuard"
    else
      install -m755 "$bin/PointerGuard" "$path/Contents/Helpers/PointerGuard"
      codesign --force --options runtime --sign - "$path/Contents/Helpers/PointerGuard"
    fi
  fi
  python3 -c 'import sys,plistlib; n=sys.argv[1]; plistlib.dump({"CFBundleExecutable":n,"CFBundleIdentifier":"local.dogcursor.balllab."+n,"CFBundleName":n,"NSPrincipalClass":"NSApplication","CFBundlePackageType":"APPL","LSUIElement":True,"LSMinimumSystemVersion":"14.0"},open(sys.argv[2],"wb"))' "$name" "$path/Contents/Info.plist"
  codesign --force --options runtime --sign - "$path"
  codesign --verify --deep --strict "$path"
  if [[ "$name" == DoudouBallLab && -n "${1:-}" ]]; then
    cmp "$path/Contents/Helpers/PointerGuard" "$1/Contents/Helpers/PointerGuard"
    shasum -a 256 "$path/Contents/Helpers/PointerGuard" "$1/Contents/Helpers/PointerGuard"
  fi
done

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../../.."
source Experiments/BallLab/QA/layout.sh
src="$pkg"
bin="$scratch/release"
lab="$qa/build"
mkdir -p "$lab"
# This standalone synthetic AppKit fixture never enters the product.
for name in Controls TargetProbe; do
  app="$lab/BallLab$name.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  exe="$app/Contents/MacOS/BallLab$name"
  if [[ "$name" == Controls ]]; then
    swiftc -O -parse-as-library -target arm64-apple-macos14.0 "$src/QA/Controls.swift" -o "$exe"
  else
    swiftc -O -parse-as-library -target arm64-apple-macos14.0 -I "$bin" \
      "$bin"/{RedCollarKit,WheatKit}.o "$src/Sources/BallLab/Surfaces.swift" "$src/QA/TargetProbe.swift" -o "$exe"
    ditto "$bin/Wheat_RedCollarKit.bundle" "$app/Contents/Resources/Wheat_RedCollarKit.bundle"
  fi
  python3 -c 'import sys,plistlib; n=sys.argv[1]; plistlib.dump({"CFBundleExecutable":"BallLab"+n,"CFBundleIdentifier":"local.dogcursor.balllab."+n,"CFBundleName":"BallLab"+n,"NSPrincipalClass":"NSApplication","CFBundlePackageType":"APPL","LSUIElement":True,"LSMinimumSystemVersion":"14.0"},open(sys.argv[2],"wb"))' "$name" "$app/Contents/Info.plist"
  codesign --force --options runtime --sign - "$app"
  codesign --verify --deep --strict "$app"
done
touch "$TMPDIR/BallLab-Controls-7892.log" "$TMPDIR/BallLab-Probe-7892.log"

#!/bin/bash
# Developer ID only. Does not submit anything. No XcodeGen, store profiles,
# App Store projects or modifications of the existing checkout are needed.
set -euo pipefail
umask 077
cd "$(dirname "$0")/../.."
source Experiments/BallLab/QA/layout.sh
mkdir -p "$scratch" "$qa/logs"
identity=$(python3 -B script/doudou_signing.py)
[[ -n "$identity" ]] || { echo "Missing Developer ID Application identity" >&2; exit 1; }
swift build --package-path "$pkg" --scratch-path "$scratch" -c release --jobs 2
bin="$scratch/release"
stage="$(mktemp -d "$qa/signed-XXXXXXXX")"
umask 022
app="$stage/Doudou Ball Lab.app"
mkdir -p "$app/Contents/"{Helpers,MacOS,Resources}
install -m 755 "$bin/DoudouBallLab" "$app/Contents/MacOS/DoudouBallLab"
install -m 755 "$bin/PointerGuard" "$app/Contents/Helpers/PointerGuard"
install -m 644 "$pkg/Info.plist" "$app/Contents/Info.plist"
# Build the generator separately. No previous desktop app or dist/ is required.
swift build --scratch-path "$scratch/icon-tools" -c release --jobs 2 --product RedCollarRender
script/render_portrait_icon.sh "$scratch/icon-tools/release/RedCollarRender" \
  "$app/Contents/Resources/BallLab.icns" --tennis --scale 0.553
ditto --norsrc "$bin/Wheat_RedCollarKit.bundle" "$app/Contents/Resources/Wheat_RedCollarKit.bundle"
plutil -lint "$app/Contents/Info.plist"
codesign --force --options runtime --timestamp --sign "$identity" --identifier com.kaede.doudouballlab.guard "$app/Contents/Helpers/PointerGuard"
codesign --force --options runtime --timestamp --sign "$identity" "$app"
codesign --verify --strict --deep --verbose=2 "$app"
for executable in "$app" "$app/Contents/Helpers/PointerGuard"; do
  codesign -dvvv "$executable" 2>&1 | grep -E '^(Authority|Identifier|TeamIdentifier|Timestamp|CodeDirectory|CDHash)='
done
archive="$stage/Doudou-Ball-Lab-$version-$build-arm64-notary.zip"
ditto -c -k --keepParent --norsrc "$app" "$archive"
python3 -B "$pkg/verify.py" "$archive"
printf '%s\n' "$stage" > "$qa/logs/signed-stage.txt"
printf 'Signed build staged at %s\n' "$stage"

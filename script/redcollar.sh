#!/usr/bin/env bash
# The personal edition has its own executable, resource bundle and destination.
# Never replace or restart Wheat.
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:---build}"
case "$mode" in
  --build|--verify|--run) ;;
  *) echo 'usage: script/redcollar.sh [--build|--verify|--run]' >&2; exit 2 ;;
esac
case "${2:-}" in
  --tennis) product=DoudouPlay; title=豆豆; proof="$PWD/.qa/tennis"; version=3; flags=(--tennis --scale 0.553) ;;
  --doudou) product=Doudou; title=豆豆; proof="$PWD/.qa/doudou"; version=2; flags=(--doudou --scale 0.553) ;;
  '') product=RedCollar; title=红项圈; proof="$PWD/.qa/portrait"; version=1; flags=(--scale 0.49) ;;
  *) echo "Unknown edition" >&2; exit 2 ;;
esac
swift build -c release --product RedCollar
swift build -c release --product RedCollarRender
bin="$(swift build -c release --show-bin-path)"
output="$PWD/dist/$product"
mkdir -p "$output" "$proof"
app="$output/$product.app"
zip="$output/$product-app.zip"
work="$(mktemp -d "$PWD/.build/$product-XXXXXX")"
receipt="$(mktemp "${TMPDIR:-/tmp}/$product-frame-XXXXXX")"
trap 'rm -rf "$work"; rm -f "$receipt"' EXIT
stage="$work/$product.app"
resources="$stage/Contents/Resources"
icons="$work/$product.iconset"
mkdir -p "$stage/Contents/MacOS" "$resources" "$icons"
install -m 755 "$bin/RedCollar" "$stage/Contents/MacOS/$product"
ditto "$bin/Wheat_RedCollarKit.bundle" "$resources/Wheat_RedCollarKit.bundle"
"$bin/RedCollarRender" "${flags[@]}" --view icon --w 1024 --h 1024 --q 2 --out "$icons/icon_512x512@2x.png"
for pt in 16 32 128 256 512; do
  sips -z "$pt" "$pt" "$icons/icon_512x512@2x.png" --out "$icons/icon_${pt}x${pt}.png" >/dev/null
  if [[ "$pt" -lt 512 ]]; then
    sips -z "$((pt*2))" "$((pt*2))" "$icons/icon_512x512@2x.png" --out "$icons/icon_${pt}x${pt}@2x.png" >/dev/null
  fi
done
iconutil -c icns "$icons" -o "$resources/$product.icns"
cat >"$stage/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>$product</string>
  <key>CFBundleIdentifier</key><string>local.dogcursor.$product</string>
  <key>CFBundleName</key><string>$title</string>
  <key>CFBundleDisplayName</key><string>$title</string>
  <key>CFBundleIconFile</key><string>$product.icns</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version.0</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
</dict></plist>
PLIST
plutil -lint "$stage/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$stage"
codesign --verify --deep --strict "$stage"
# Archive only the clean staging bundle, without extended attributes.
ditto -c -k --norsrc --keepParent "$stage" "$work/$product-app.zip"
test "$(stat -f%z "$work/$product-app.zip")" -lt 50000000
if [[ -d "$app" ]]; then
  test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.dogcursor.$product
  mv "$app" "$work/previous.app"
fi
mv "$stage" "$app"
mv "$work/$product-app.zip" "$zip"
case "$mode" in
  --run) /usr/bin/open -n "$app" ;;
  --verify)
    unzip -tq "$zip"
    ditto -x -k "$zip" "$work/Extracted"
    copy="$work/Extracted/$product.app"
    diff -rq "$app" "$copy"
    for build in "$app" "$copy"; do
      codesign --verify --verbose=2 --deep --strict "$build"
      log="$proof/launch.log"
      if [[ "$build" = "$copy" ]]; then log="$proof/unpacked-launch.log"; fi
      # LaunchServices can only open the redirected stream in its local temporary area.
      : >"$receipt"
      /usr/bin/open -n -W -g --stdout "$receipt" "$build" --args --inspection
      cp "$receipt" "$log"
      grep -F "$title Metal frame completed" "$log"
    done ;;
esac
printf '%s\n' "$app" "$zip"

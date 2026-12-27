#!/usr/bin/env bash
set -euo pipefail
MODE="${1:-run}"
APP_NAME="Wheat"
BUNDLE_ID="local.dogcursor.Wheat"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
APP_BUNDLE="$ROOT_DIR/dist/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_BINARY="$APP_CONTENTS/MacOS/$APP_NAME"
APP_RESOURCES="$APP_CONTENTS/Resources"
INFO_PLIST="$APP_CONTENTS/Info.plist"
case "$MODE" in
  run|--debug|--logs|--telemetry|--verify|--build) ;;
  *) echo "usage: $0 [run|--debug|--logs|--telemetry|--verify|--build]" >&2; exit 2 ;;
esac
# Only a previous preview launched from this exact workspace may be replaced.
if [[ "$MODE" != "--build" ]]; then
  while read -r pid; do
    [[ -n "$pid" ]] || continue
    if [[ "$(ps -p "$pid" -o command=)" = "$APP_BINARY"* ]]; then
      kill -TERM "$pid"
    fi
  done < <(pgrep -x "$APP_NAME" || true)
fi
swift build -c release
BIN="$(swift build -c release --show-bin-path)"
mkdir -p "$APP_CONTENTS/MacOS" "$APP_RESOURCES"
install -m 755 "$BIN/Wheat" "$APP_BINARY"
ditto "$BIN/Wheat_WheatKit.bundle" "$APP_RESOURCES/Wheat_WheatKit.bundle"
# The app icon is another view of the same procedural dog.
ICONSET="$ROOT_DIR/.build/Wheat.iconset"
mkdir -p "$ICONSET"
if [[ ! -f "$APP_RESOURCES/Wheat.icns" || "$BIN/WheatRender" -nt "$APP_RESOURCES/Wheat.icns" ||
      Sources/WheatKit/Corgi.metal -nt "$APP_RESOURCES/Wheat.icns" ]]; then
  "$BIN/WheatRender" --icon --w 1024 --h 1024 --q 2 --out "$ICONSET/icon_512x512@2x.png"
  for points in 16 32 128 256 512; do
    sips -z "$points" "$points" "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${points}x${points}.png" >/dev/null
    if [ "$points" -lt 512 ]; then
      sips -z "$((2*points))" "$((2*points))" "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${points}x${points}@2x.png" >/dev/null
    fi
  done
  iconutil -c icns "$ICONSET" -o "$APP_RESOURCES/Wheat.icns"
fi
cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>小麦</string>
  <key>CFBundleIconFile</key><string>Wheat.icns</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDevelopmentRegion</key><string>zh-Hans</string>
</dict></plist>
PLIST
codesign --force --sign - --timestamp=none "$APP_BUNDLE"
codesign --verify --strict "$APP_BUNDLE"
case "$MODE" in
  --build) echo "$APP_BUNDLE" ;;
  --debug) lldb -- "$APP_BINARY" ;;
  --verify)
    proof="$(mktemp "${TMPDIR:-/tmp}/Wheat-preview-XXXXXX")"
    /usr/bin/open -n -g --stdout "$proof" "$APP_BUNDLE" --args --inspection
    for i in {1..100}; do
      if grep -q 'Metal frame completed' "$proof" && pgrep -x "$APP_NAME" >/dev/null; then
        echo "Launched $APP_BUNDLE"
        cat "$proof"
        exit 0
      fi
      sleep 0.1
    done
    echo "No completed Metal frame after launch" >&2; exit 1 ;;
  --logs|--telemetry)
    /usr/bin/open -n "$APP_BUNDLE"
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\" OR subsystem == \"$BUNDLE_ID\"" ;;
  run) /usr/bin/open -n "$APP_BUNDLE" ;;
esac

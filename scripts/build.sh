#!/usr/bin/env bash
# Builds Ledge.app into ./build. Usage: scripts/build.sh [debug|release] [--run]
set -euo pipefail
cd "$(dirname "$0")/.."

CONFIG="${1:-release}"
APP="build/Ledge.app"
HELPER="libLedgeMediaHelper.dylib"

swift build -c "$CONFIG"
swift build -c "$CONFIG" --product LedgeMediaHelper
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/Ledge" "$APP/Contents/MacOS/Ledge"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Icon: compile the Icon Composer document (from scripts/make-icon.swift) into Assets.car, which macOS 26 shows
# as Liquid Glass with the dark, clear and tinted looks. AppIcon.icns is the flat fallback for builds without
# actool (actool writes an .icns too, but only up to 256 px, so ours replaces it).
if xcrun --find actool >/dev/null 2>&1; then
  PARTIAL="$(mktemp -d)"
  xcrun actool Resources/AppIcon.icon --compile "$APP/Contents/Resources" \
    --platform macosx --minimum-deployment-target 26.0 --app-icon AppIcon \
    --output-partial-info-plist "$PARTIAL/icon.plist" --errors >/dev/null
  rm -rf "$PARTIAL"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Loaded into /usr/bin/perl at runtime to read Now Playing (see NowPlayingService); sign it on its own.
cp "$BIN_DIR/$HELPER" "$APP/Contents/Frameworks/$HELPER"
codesign --force --sign - "$APP/Contents/Frameworks/$HELPER" >/dev/null
scripts/sign.sh "$APP"
echo "Built $APP"

if [[ "${2:-}" == "--run" ]]; then
  pkill -x Ledge 2>/dev/null || true
  open "$APP"
fi

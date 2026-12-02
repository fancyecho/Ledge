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
if [[ -f Resources/AppIcon.icns ]]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
# Loaded into /usr/bin/perl at runtime to read Now Playing (see NowPlayingService); sign it on its own.
cp "$BIN_DIR/$HELPER" "$APP/Contents/Frameworks/$HELPER"
codesign --force --sign - "$APP/Contents/Frameworks/$HELPER" >/dev/null
scripts/sign.sh "$APP"
echo "Built $APP"

if [[ "${2:-}" == "--run" ]]; then
  pkill -x Ledge 2>/dev/null || true
  open "$APP"
fi

#!/usr/bin/env bash
# Builds Nudge in release mode and assembles build/Nudge.app (ad-hoc signed).
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${CONFIG:-release}"
swift build -c "$CONFIG" --product Nudge
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
APP="build/Nudge.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Nudge" "$APP/Contents/MacOS/Nudge"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ ! -f build/AppIcon.icns ]; then
  swift scripts/make-icon.swift build/AppIcon.iconset >/dev/null 2>&1 && iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns || echo "warning: icon generation skipped"
fi
[ -f build/AppIcon.icns ] && cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - --timestamp=none "$APP"
echo "Built $APP"

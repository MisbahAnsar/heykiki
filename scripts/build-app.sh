#!/usr/bin/env bash
# Builds Nudge in release mode and assembles build/Nudge.app.
# Signed with a stable local identity (scripts/signing-identity.sh) so privacy permissions survive
# rebuilds; falls back to ad-hoc signing if that fails or NUDGE_ADHOC=1.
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
# Menu bar mascot (headphones blob) — template PNGs for light/dark menu bar.
cp Resources/MenuBarIcon.png Resources/MenuBarIcon@2x.png Resources/MenuBarIcon@3x.png "$APP/Contents/Resources/" 2>/dev/null || true
# Large ghost artwork for the welcome tour.
cp Resources/MenuBarIcon-master.png "$APP/Contents/Resources/KikiGhost.png" 2>/dev/null || true
# Soft-focus sky & meadow background for the welcome tour and Settings (see CREDITS.md).
cp Resources/KikiSky.jpg "$APP/Contents/Resources/KikiSky.jpg" 2>/dev/null || true
if [ ! -f build/AppIcon.icns ]; then
  swift scripts/make-icon.swift build/AppIcon.iconset >/dev/null 2>&1 && iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns || echo "warning: icon generation skipped"
fi
[ -f build/AppIcon.icns ] && cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
SIGNED=0
if [ "${NUDGE_ADHOC:-0}" != "1" ] && ID="$(scripts/signing-identity.sh 2>/dev/null)" && [ -n "$ID" ]; then
  KC="$HOME/Library/Application Support/Nudge/signing/nudge-signing.keychain-db"
  if codesign --force --sign "$ID" --keychain "$KC" --timestamp=none \
       -r='designated => identifier "com.misbah.nudge" and certificate leaf = H"'"$ID"'"' "$APP" 2>/dev/null; then
    SIGNED=1; echo "Signed with Nudge Local Signing ($ID)"
  fi
fi
if [ "$SIGNED" = "0" ]; then
  echo "warning: using ad-hoc signature (permissions will need re-granting after each rebuild)"
  codesign --force --sign - --timestamp=none "$APP"
fi
echo "Built $APP"

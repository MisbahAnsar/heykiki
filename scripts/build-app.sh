#!/usr/bin/env bash
# Builds HeyKiki in release mode and assembles build/HeyKiki.app.
# (The SwiftPM product is still called "Nudge" internally; the bundle, executable and id are HeyKiki.)
# Signed with a stable local identity (scripts/signing-identity.sh) so privacy permissions survive
# rebuilds; falls back to ad-hoc signing if that fails or HEYKIKI_ADHOC=1.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${CONFIG:-release}"
swift build -c "$CONFIG" --product Nudge
swift build -c "$CONFIG" --product NudgeHook
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
APP="build/HeyKiki.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Nudge" "$APP/Contents/MacOS/HeyKiki"
# The hook command Claude Code runs (Settings › Claude Code).
mkdir -p "$APP/Contents/Helpers"
cp "$BIN_DIR/NudgeHook" "$APP/Contents/Helpers/heykiki-hook"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Menu bar mascot (headphones blob) — template PNGs for light/dark menu bar.
cp Resources/MenuBarIcon.png Resources/MenuBarIcon@2x.png Resources/MenuBarIcon@3x.png "$APP/Contents/Resources/" 2>/dev/null || true
# Large ghost artwork for the welcome tour.
cp Resources/MenuBarIcon-master.png "$APP/Contents/Resources/KikiGhost.png" 2>/dev/null || true
if [ ! -f build/AppIcon.icns ] || [ scripts/make-icon.swift -nt build/AppIcon.icns ]; then
  swift scripts/make-icon.swift build/AppIcon.iconset >/dev/null 2>&1 && iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns || echo "warning: icon generation skipped"
fi
[ -f build/AppIcon.icns ] && cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
SIGNED=0
if [ "${HEYKIKI_ADHOC:-${NUDGE_ADHOC:-0}}" != "1" ] && ID="$(scripts/signing-identity.sh 2>/dev/null)" && [ -n "$ID" ]; then
  KC="$HOME/Library/Application Support/HeyKiki/signing/heykiki-signing.keychain-db"
  # Nested code is signed first, then the bundle that contains it.
  codesign --force --sign "$ID" --keychain "$KC" --timestamp=none --identifier lol.heykiki.app.hook "$APP/Contents/Helpers/heykiki-hook" 2>/dev/null || true
  if codesign --force --sign "$ID" --keychain "$KC" --timestamp=none \
       -r='designated => identifier "lol.heykiki.app" and certificate leaf = H"'"$ID"'"' "$APP" 2>/dev/null; then
    SIGNED=1; echo "Signed with HeyKiki Local Signing ($ID)"
  fi
fi
if [ "$SIGNED" = "0" ]; then
  echo "warning: using ad-hoc signature (permissions will need re-granting after each rebuild)"
  codesign --force --sign - --timestamp=none --identifier lol.heykiki.app.hook "$APP/Contents/Helpers/heykiki-hook"
  codesign --force --sign - --timestamp=none "$APP"
fi
echo "Built $APP"

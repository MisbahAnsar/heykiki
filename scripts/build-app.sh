#!/usr/bin/env bash
# Builds HeyKiki in release mode and assembles build/HeyKiki.app.
# (The SwiftPM product is still called "Nudge" internally; the bundle, executable and id are HeyKiki.)
# Signed with a stable local identity (scripts/signing-identity.sh) so privacy permissions survive
# rebuilds; falls back to ad-hoc signing if that fails or HEYKIKI_ADHOC=1.
#
# Release hygiene: the build output is checked for warnings. The only lines ignored are the linker's
# "search path '/Library/Developer/CommandLineTools/...' not found" notes, which come from how SwiftPM is set up
# with the Command Line Tools (no Xcode), not from HeyKiki's code. Any other warning is listed at the end;
# STRICT=1 makes it fail the build. HEYKIKI_VERSION=1.2.3 and HEYKIKI_BUILD=42 stamp the bundle (see RELEASING.md).
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG="${CONFIG:-release}"
LOG="$(mktemp -t heykiki-build)"
trap 'rm -f "$LOG"' EXIT
build() {
  if ! swift build -c "$CONFIG" "$@" >"$LOG.part" 2>&1; then cat "$LOG.part"; rm -f "$LOG.part"; exit 1; fi
  cat "$LOG.part" >>"$LOG"; rm -f "$LOG.part"
}
build --product Nudge
build --product NudgeHook
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
WARNINGS="$(grep -E "warning:" "$LOG" | grep -vE "ld: warning: search path '/Library/Developer/CommandLineTools/[^']*' not found" | sort -u || true)"
if [ -n "$WARNINGS" ]; then
  echo "$WARNINGS"
  echo "Build warnings: $(printf '%s\n' "$WARNINGS" | wc -l | tr -d ' ')"
  if [ "${STRICT:-0}" = "1" ]; then echo "STRICT=1: failing on warnings"; exit 1; fi
else
  echo "Build warnings: 0 ($CONFIG)"
fi
APP="build/HeyKiki.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Nudge" "$APP/Contents/MacOS/HeyKiki"
# The hook command Claude Code runs (Settings › Claude Code).
mkdir -p "$APP/Contents/Helpers"
cp "$BIN_DIR/NudgeHook" "$APP/Contents/Helpers/heykiki-hook"
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Optional version stamp for a release (Resources/Info.plist keeps the checked-in values).
[ -n "${HEYKIKI_VERSION:-}" ] && /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $HEYKIKI_VERSION" "$APP/Contents/Info.plist"
[ -n "${HEYKIKI_BUILD:-}" ] && /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $HEYKIKI_BUILD" "$APP/Contents/Info.plist"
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

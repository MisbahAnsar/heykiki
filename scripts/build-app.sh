#!/usr/bin/env bash
# Builds HeyKiki in release mode and assembles build/HeyKiki.app.
# (The SwiftPM product is still called "Nudge" internally; the bundle, executable and id are HeyKiki.)
# Apple silicon only (--arch arm64). Sparkle.framework is copied into Contents/Frameworks.
# Signed with a stable local identity (scripts/signing-identity.sh) so privacy permissions survive
# rebuilds; falls back to ad-hoc signing if that fails or HEYKIKI_ADHOC=1.
#
# Release hygiene: the build output is checked for warnings. The only lines ignored are the linker's
# "search path '/Library/Developer/CommandLineTools/...' not found" notes, which come from how SwiftPM is set up
# with the Command Line Tools (no Xcode), not from HeyKiki's code. Any other warning is listed at the end;
# STRICT=1 makes it fail the build. HEYKIKI_VERSION=1.2.3 and HEYKIKI_BUILD=42 stamp the bundle (see RELEASING.md).
# HEYKIKI_RELEASE=1 (set by release.sh) fails if the Sparkle public key is still a placeholder.
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck source=sparkle.sh
source "$(dirname "$0")/sparkle.sh"
CONFIG="${CONFIG:-release}"
if [ "${HEYKIKI_RELEASE:-0}" = "1" ]; then
  SPARKLE_KEY="$(sparkle_public_key)"
  if ! sparkle_key_is_usable "$SPARKLE_KEY"; then
    echo "Sparkle public key is missing or still a placeholder." >&2
    echo "Put the generate_keys public key in Config/sparkle-public-key.txt (or HEYKIKI_SPARKLE_PUBLIC_KEY)." >&2
    exit 1
  fi
fi
LOG="$(mktemp -t heykiki-build)"
trap 'rm -f "$LOG"' EXIT
build() {
  if ! swift build --arch arm64 -c "$CONFIG" "$@" >"$LOG.part" 2>&1; then cat "$LOG.part"; rm -f "$LOG.part"; exit 1; fi
  cat "$LOG.part" >>"$LOG"; rm -f "$LOG.part"
}
build --product Nudge
BIN_DIR="$(swift build --arch arm64 -c "$CONFIG" --show-bin-path)"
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
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/Nudge" "$APP/Contents/MacOS/HeyKiki"
# SwiftPM with the Command Line Tools records the deployment target (14.0) as the SDK. macOS reads that field to
# decide how an app looks, so it drew HeyKiki in compatibility mode: the old small window controls, switches and
# sidebar. Record the SDK actually built against; the minimum macOS stays 14.0. Must happen before signing.
MINOS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"
SDK="$(xcrun --sdk macosx --show-sdk-version)"
BIN="$APP/Contents/MacOS/HeyKiki"
xcrun vtool -set-build-version macos "$MINOS" "$SDK" -replace -output "$BIN.sdk" "$BIN" 2>/dev/null
mv "$BIN.sdk" "$BIN"
chmod +x "$BIN"
if ! otool -l "$BIN" | grep -A4 LC_BUILD_VERSION | grep -q "sdk $SDK"; then
  echo "HeyKiki binary does not record SDK $SDK; it would run with the old system look" >&2
  exit 1
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
# Optional version stamp for a release (Resources/Info.plist keeps the checked-in values).
[ -n "${HEYKIKI_VERSION:-}" ] && /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $HEYKIKI_VERSION" "$APP/Contents/Info.plist"
[ -n "${HEYKIKI_BUILD:-}" ] && /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $HEYKIKI_BUILD" "$APP/Contents/Info.plist"

# heykiki://dev/... addresses can run and approve requests, and any website can open one: never in a release.
[ "${HEYKIKI_RELEASE:-0}" = "1" ] || /usr/libexec/PlistBuddy -c "Add :HKDeveloperURLs bool true" "$APP/Contents/Info.plist"

SPARKLE_KEY="$(sparkle_public_key)"
/usr/libexec/PlistBuddy -c "Set :CFBundleIconName AppIcon" "$APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$APP/Contents/Info.plist"
if sparkle_key_is_usable "$SPARKLE_KEY"; then
  /usr/libexec/PlistBuddy -c "Delete :SUPublicEDKey" "$APP/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $SPARKLE_KEY" "$APP/Contents/Info.plist"
elif [ "${HEYKIKI_RELEASE:-0}" = "1" ]; then
  echo "Sparkle public key is missing or still a placeholder." >&2
  echo "Put the generate_keys public key in Config/sparkle-public-key.txt (or HEYKIKI_SPARKLE_PUBLIC_KEY)." >&2
  exit 1
else
  echo "warning: Sparkle public key is a placeholder; auto-updates will not verify (ok for local builds)"
fi

SPARKLE_SRC="$(sparkle_framework_src)"
if [ -z "$SPARKLE_SRC" ] || [ ! -d "$SPARKLE_SRC" ]; then
  echo "Sparkle.framework not found under .build/artifacts (did SwiftPM resolve Sparkle?)" >&2
  exit 1
fi
ditto "$SPARKLE_SRC" "$APP/Contents/Frameworks/Sparkle.framework"
thin_tree_to_arm64 "$APP"
if ! verify_arm64_only "$APP"; then
  echo "HeyKiki.app contains a Mach-O that is not arm64-only" >&2
  exit 1
fi
if ! otool -L "$APP/Contents/MacOS/HeyKiki" | grep -q 'Sparkle.framework'; then
  echo "HeyKiki is not linked against Sparkle.framework" >&2
  otool -L "$APP/Contents/MacOS/HeyKiki" >&2
  exit 1
fi

# Menu bar mascot (headphones blob) — template PNGs for light/dark menu bar.
cp Resources/MenuBarIcon.png Resources/MenuBarIcon@2x.png Resources/MenuBarIcon@3x.png "$APP/Contents/Resources/" 2>/dev/null || true
# Large ghost artwork for the welcome tour.
cp Resources/MenuBarIcon-master.png "$APP/Contents/Resources/KikiGhost.png" 2>/dev/null || true
# Bundled intro and voice-preview clips (generated locally; never commit API keys).
mkdir -p "$APP/Contents/Resources"
if [ -d Resources/Sounds ]; then
  cp Resources/Sounds/*.wav "$APP/Contents/Resources/" 2>/dev/null || true
fi
if [ ! -f build/AppIcon.icns ] || [ scripts/make-icon.swift -nt build/AppIcon.icns ]; then
  swift scripts/make-icon.swift build/AppIcon.iconset >/dev/null 2>&1 && iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns || echo "warning: icon generation skipped"
fi
[ -f build/AppIcon.icns ] && cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
SIGNED=0
if [ "${HEYKIKI_ADHOC:-${NUDGE_ADHOC:-0}}" != "1" ] && ID="$(scripts/signing-identity.sh 2>/dev/null)" && [ -n "$ID" ]; then
  KC="$HOME/Library/Application Support/HeyKiki/signing/heykiki-signing.keychain-db"
  LOCAL_SIGN=(--sign "$ID" --keychain "$KC" --timestamp=none)
  # Nested code is signed first, then the bundle that contains it. No --deep. No hardened runtime here:
  # release.sh re-signs with Developer ID + --options runtime --timestamp.
  sign_sparkle_inside_out "$APP" "${LOCAL_SIGN[@]}" 2>/dev/null || true
  if codesign --force "${LOCAL_SIGN[@]}" \
       -r='designated => identifier "lol.heykiki.app" and certificate leaf = H"'"$ID"'"' "$APP" 2>/dev/null; then
    SIGNED=1; echo "Signed with HeyKiki Local Signing ($ID)"
  fi
fi
if [ "$SIGNED" = "0" ]; then
  echo "warning: using ad-hoc signature (permissions will need re-granting after each rebuild)"
  sign_sparkle_inside_out "$APP" --sign - --timestamp=none
  codesign --force --sign - --timestamp=none "$APP"
fi
echo "Built $APP (arm64, Sparkle $(otool -L "$APP/Contents/MacOS/HeyKiki" | awk '/Sparkle.framework/{print $1; exit}'))"

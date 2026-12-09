#!/usr/bin/env bash
# Builds, Developer ID signs, notarizes and staples HeyKiki.app and a DMG, then writes the Sparkle appcast.
# Needs: a Developer ID Application certificate and a notarytool keychain profile (see RELEASING.md).
# notarytool and stapler ship with the Command Line Tools; no Xcode needed.
#
#   HEYKIKI_VERSION=1.0.0 HEYKIKI_BUILD=3 HEYKIKI_SIGN_ID=<SHA-1 of the cert> ./scripts/release.sh
#
# HEYKIKI_SIGN_ID  SHA-1 of the Developer ID Application certificate (use the SHA-1, not the name, if the
#                  certificate exists in more than one keychain). Find it: security find-identity -v -p codesigning
# HEYKIKI_NOTARY_PROFILE  notarytool keychain profile name (default heykiki-notary)
# Output: build/HeyKiki.app (stapled), build/HeyKiki-<version>.dmg (signed, notarized, stapled),
#         website/public/appcast.xml and website/public/downloads/HeyKiki.dmg (latest).
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/Library/Developer/CommandLineTools/usr/bin:$PATH"
# shellcheck source=sparkle.sh
source "$(dirname "$0")/sparkle.sh"
: "${HEYKIKI_VERSION:?set HEYKIKI_VERSION, e.g. 1.0.0}"
: "${HEYKIKI_BUILD:?set HEYKIKI_BUILD, an integer higher than the last release}"
: "${HEYKIKI_SIGN_ID:?set HEYKIKI_SIGN_ID to the Developer ID Application certificate SHA-1}"
PROFILE="${HEYKIKI_NOTARY_PROFILE:-heykiki-notary}"
APP="build/HeyKiki.app"
DMG="build/HeyKiki-$HEYKIKI_VERSION.dmg"
ZIP="build/HeyKiki.zip"
SIGN=(codesign --force --options runtime --timestamp --sign "$HEYKIKI_SIGN_ID")
export HEYKIKI_RELEASE=1

step() { printf '\n==> %s\n' "$*"; }
notarize() {  # notarize <file>; fails unless Apple says Accepted
  local out; out="$(xcrun notarytool submit "$1" --keychain-profile "$PROFILE" --wait 2>&1)"; echo "$out" | grep -E "id:|status:" | head -3
  if ! echo "$out" | grep -q "status: Accepted"; then
    local id; id="$(echo "$out" | awk '/id:/{print $2; exit}')"
    echo "Notarization did not succeed for $1; log:"; xcrun notarytool log "$id" --keychain-profile "$PROFILE" || true; exit 1
  fi
}

step "Self-tests"
swift run --arch arm64 NudgeSelfTest 2>&1 | tee /dev/stderr | grep -q " 0 failed"

step "Build $HEYKIKI_VERSION ($HEYKIKI_BUILD)"
./scripts/build-app.sh

step "Sign inside-out (Sparkle helpers, app; hardened runtime, secure timestamp; no --deep)"
sign_sparkle_inside_out "$APP" --options runtime --timestamp --sign "$HEYKIKI_SIGN_ID"
"${SIGN[@]}" --entitlements Config/HeyKiki.entitlements "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
# Read the whole codesign dump: grep -q closes the pipe early and trips `set -o pipefail`.
if ! codesign -dvv "$APP" 2>&1 | grep "flags=0x10000(runtime)" >/dev/null; then
  echo "HeyKiki.app is missing the hardened runtime" >&2
  exit 1
fi
if ! verify_arm64_only "$APP"; then
  echo "signed app is not arm64-only" >&2
  exit 1
fi

step "Notarize and staple the app"
rm -f "$ZIP"; ditto -c -k --keepParent "$APP" "$ZIP"
notarize "$ZIP"
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"

step "DMG"
STAGE="$(mktemp -d)"; trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/HeyKiki.app"; ln -s /Applications "$STAGE/Applications"
# Build read-write first so the volume can carry the app icon (.VolumeIcon.icns + custom-icon Finder flag), then compress.
RW="$STAGE.rw.dmg"; MNT="$(mktemp -d)"
rm -f "$DMG" "$RW"; hdiutil create -volname HeyKiki -srcfolder "$STAGE" -ov -format UDRW -fs HFS+ "$RW"
hdiutil attach "$RW" -mountpoint "$MNT" -nobrowse -noverify -noautoopen -quiet
cp "$APP/Contents/Resources/AppIcon.icns" "$MNT/.VolumeIcon.icns"
SetFile -a C "$MNT"; SetFile -a V "$MNT/.VolumeIcon.icns"
mkdir -p "$MNT/.background"
if [ ! -f Resources/dmg-background.png ]; then
  swift scripts/make-dmg-background.swift Resources/dmg-background.png || true
fi
if [ -f Resources/dmg-background.png ]; then
  cp Resources/dmg-background.png "$MNT/.background/background.png"
  SetFile -a V "$MNT/.background"
fi
# Icon positions: HeyKiki.app on the left, Applications alias on the right, window sized to the background.
osascript <<'APPLESCRIPT' || true
tell application "Finder"
  tell disk "HeyKiki"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set bounds of container window to {120, 120, 660, 480}
    set opts to icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 128
    try
      set background picture of opts to file ".background:background.png"
    end try
    delay 0.4
    set position of item "HeyKiki.app" to {150, 180}
    set position of item "Applications" to {390, 180}
    close
    open
    update without registering applications
    delay 1
  end tell
end tell
APPLESCRIPT
VOLINFO="$(GetFileInfo "$MNT")"   # captured first: grep -q on a pipe can trip pipefail
case "$VOLINFO" in *"attributes: "*C*) ;; *) echo "volume custom-icon flag not set" >&2; hdiutil detach "$MNT" -quiet; exit 1 ;; esac
sync; hdiutil detach "$MNT" -quiet; rmdir "$MNT"
hdiutil convert "$RW" -format UDZO -o "$DMG"; rm -f "$RW"
"${SIGN[@]}" "$DMG"
notarize "$DMG"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"

step "Gatekeeper"
spctl --assess --type execute -vv "$APP"
spctl -a -t open --context context:primary-signature -vv "$DMG"
shasum -a 256 "$DMG"; ls -l "$DMG"

step "Sparkle appcast"
RELEASES="build/releases"
mkdir -p "$RELEASES" website/public/downloads
cp "$DMG" "$RELEASES/HeyKiki-$HEYKIKI_VERSION.dmg"
cp "$DMG" "website/public/downloads/HeyKiki-$HEYKIKI_VERSION.dmg"
cp "$DMG" "website/public/downloads/HeyKiki.dmg"
NOTES="Config/release-notes/$HEYKIKI_VERSION.md"
if [ -f "$NOTES" ]; then
  cp "$NOTES" "$RELEASES/HeyKiki-$HEYKIKI_VERSION.md"
fi
GEN="$(sparkle_bin generate_appcast)" || { echo "generate_appcast not found under .build/artifacts" >&2; exit 1; }
# Signs each archive with the EdDSA key in the login Keychain (never written to the repo).
"$GEN" --download-url-prefix "https://heykiki.lol/downloads/" "$RELEASES"
[ -f "$RELEASES/appcast.xml" ] || { echo "generate_appcast did not write $RELEASES/appcast.xml" >&2; exit 1; }
cp "$RELEASES/appcast.xml" website/public/appcast.xml
echo "Wrote website/public/appcast.xml and website/public/downloads/HeyKiki.dmg"

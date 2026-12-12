#!/usr/bin/env bash
# Builds the HeyKiki DMG with its Finder layout (background, window size, icon positions, volume icon).
# Used by release.sh; run it on its own to check the layout without signing or notarizing:
#
#   ./scripts/make-dmg.sh build/HeyKiki.app /tmp/HeyKiki-test.dmg
#
# The layout is saved by Finder into the volume's .DS_Store, so this needs a logged-in desktop session and
# permission for the calling terminal to control Finder (System Settings › Privacy & Security › Automation).
# Any layout failure stops the script: a DMG without its layout is never written.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/Library/Developer/CommandLineTools/usr/bin:$PATH"

APP="${1:?usage: make-dmg.sh <HeyKiki.app> <out.dmg>}"
DMG="${2:?usage: make-dmg.sh <HeyKiki.app> <out.dmg>}"
VOLNAME="HeyKiki"
BACKGROUND="Resources/dmg-background.png"

# Window content and icon centres, in points. They match scripts/make-dmg-background.swift (540×360, arrow
# at y=170 between the two icons).
WIN_X=200 WIN_Y=140 WIN_W=540 WIN_H=360 TITLEBAR=32
ICON_SIZE=128 APP_X=135 LINK_X=405 ICON_Y=170

fail() { echo "make-dmg: $*" >&2; exit 1; }
[ -d "$APP" ] || fail "no app at $APP"
[ -f "$APP/Contents/Resources/AppIcon.icns" ] || fail "$APP has no AppIcon.icns"
[ -f "$BACKGROUND" ] || swift scripts/make-dmg-background.swift "$BACKGROUND" || fail "could not draw $BACKGROUND"
BG_W="$(sips -g pixelWidth "$BACKGROUND" | awk '/pixelWidth/{print $2}')"
BG_H="$(sips -g pixelHeight "$BACKGROUND" | awk '/pixelHeight/{print $2}')"
[ "$BG_W" = "$((WIN_W * 2))" ] && [ "$BG_H" = "$((WIN_H * 2))" ] \
  || fail "$BACKGROUND is ${BG_W}×${BG_H} px; expected $((WIN_W * 2))×$((WIN_H * 2)) (${WIN_W}×${WIN_H} pt @2x)"
# Finder addresses disks by name, so a second volume with the same name would get the layout instead.
[ ! -e "/Volumes/$VOLNAME" ] || fail "/Volumes/$VOLNAME is already mounted. Eject it, then run this again."

WORK="$(mktemp -d -t heykiki-dmg)"
DEV=""
cleanup() {
  if [ -n "$DEV" ]; then hdiutil detach "$DEV" -quiet 2>/dev/null || hdiutil detach "$DEV" -force -quiet 2>/dev/null || true; fi
  rm -rf "$WORK"
}
trap cleanup EXIT
trap 'exit 1' INT TERM

STAGE="$WORK/stage"; RW="$WORK/rw.dmg"
mkdir -p "$STAGE/.background"
ditto "$APP" "$STAGE/HeyKiki.app"
ln -s /Applications "$STAGE/Applications"
cp "$BACKGROUND" "$STAGE/.background/background.png"

# Read-write first, with spare room for the volume icon and .DS_Store; compressed at the end.
SIZE_MB=$(( $(du -sm "$STAGE" | awk '{print $1}') + 40 ))
hdiutil create -volname "$VOLNAME" -srcfolder "$STAGE" -ov -format UDRW -fs HFS+ -size "${SIZE_MB}m" "$RW" >/dev/null

# Mounted where Finder can see it: no -nobrowse and no private -mountpoint (either one hides the disk from
# AppleScript, which then fails with "Can't get disk"). The real device and path come from hdiutil.
hdiutil attach "$RW" -readwrite -noverify -noautoopen -plist > "$WORK/attach.plist"
MNT=""
for i in 0 1 2 3 4 5 6 7; do
  m="$(/usr/libexec/PlistBuddy -c "Print :system-entities:$i:mount-point" "$WORK/attach.plist" 2>/dev/null || true)"
  if [ -n "$m" ]; then
    MNT="$m"
    DEV="$(/usr/libexec/PlistBuddy -c "Print :system-entities:$i:dev-entry" "$WORK/attach.plist")"
    break
  fi
done
[ -n "$MNT" ] && [ -n "$DEV" ] || fail "hdiutil attached the image but reported no mount point"
[ "$MNT" = "/Volumes/$VOLNAME" ] || fail "mounted at $MNT, expected /Volumes/$VOLNAME"

SetFile -a V "$MNT/.background"

if ! osascript - "$VOLNAME" \
    "$WIN_X" "$WIN_Y" "$((WIN_X + WIN_W))" "$((WIN_Y + WIN_H + TITLEBAR))" \
    "$ICON_SIZE" "$APP_X" "$LINK_X" "$ICON_Y" <<'APPLESCRIPT'
on run argv
  set volName to item 1 of argv
  set winBounds to {(item 2 of argv) as integer, (item 3 of argv) as integer, (item 4 of argv) as integer, (item 5 of argv) as integer}
  set iconSide to (item 6 of argv) as integer
  set appPos to {(item 7 of argv) as integer, (item 9 of argv) as integer}
  set linkPos to {(item 8 of argv) as integer, (item 9 of argv) as integer}
  with timeout of 90 seconds
    tell application "Finder"
      set seen to false
      repeat 75 times
        if exists disk volName then
          set seen to true
          exit repeat
        end if
        delay 0.2
      end repeat
      if not seen then error "Finder never saw the disk " & volName
      tell disk volName
        open
        delay 1
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        try
          set pathbar visible of container window to false
        end try
        try
          set sidebar width of container window to 0
        end try
        set bounds of container window to winBounds
        set opts to icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to iconSide
        set text size of opts to 13
        set label position of opts to bottom
        set shows item info of opts to false
        set shows icon preview of opts to true
        set background picture of opts to file ".background:background.png"
        set position of item "HeyKiki.app" of container window to appPos
        set position of item "Applications" of container window to linkPos
        update without registering applications
        delay 2
        -- Reopen once so Finder applies the bounds to a fresh window and saves them.
        close
        delay 1
        open
        delay 1
        set bounds of container window to winBounds
        update without registering applications
        delay 2
        if position of item "HeyKiki.app" of container window is not appPos then error "HeyKiki.app did not keep its position"
        if position of item "Applications" of container window is not linkPos then error "Applications did not keep its position"
        close
      end tell
    end tell
  end timeout
end run
APPLESCRIPT
then
  fail "Finder could not lay out the window (see the error above). No DMG was written."
fi

# Finder writes .DS_Store a moment after the window closes. It must hold the view options (icvp) and icon
# positions (Iloc), and point at the background picture.
layout_saved() {
  local ds="$MNT/.DS_Store"
  [ -s "$ds" ] && LC_ALL=C grep -a -q "icvp" "$ds" && LC_ALL=C grep -a -q "Iloc" "$ds" \
    && LC_ALL=C grep -a -q "background.png" "$ds"
}
saved=0
for _ in $(seq 1 30); do
  sync
  if layout_saved; then saved=1; break; fi
  sleep 1
done
[ "$saved" = 1 ] || fail ".DS_Store with the window layout was not written to $MNT. No DMG was written."

# The volume icon goes on after Finder is done: saving the window rewrites the volume's Finder info, which
# drops the custom-icon flag and deletes .VolumeIcon.icns.
cp "$APP/Contents/Resources/AppIcon.icns" "$MNT/.VolumeIcon.icns"
SetFile -a V "$MNT/.VolumeIcon.icns"
SetFile -a C "$MNT"
case "$(GetFileInfo "$MNT")" in *"attributes: "*C*) ;; *) fail "volume custom-icon flag not set" ;; esac
rm -rf "$MNT/.fseventsd" "$MNT/.Trashes" 2>/dev/null || true
sync
detached=0
for _ in $(seq 1 10); do
  if hdiutil detach "$DEV" -quiet 2>/dev/null; then detached=1; break; fi
  sleep 1
done
[ "$detached" = 1 ] || hdiutil detach "$DEV" -force -quiet || fail "could not detach $DEV"
DEV=""

rm -f "$DMG"
hdiutil convert "$RW" -format UDZO -o "$DMG" >/dev/null

# Check the finished image, not just the working copy.
CHECK="$WORK/check"; mkdir -p "$CHECK"
hdiutil attach "$DMG" -readonly -nobrowse -noverify -noautoopen -mountpoint "$CHECK" -quiet
DEV="$CHECK"
for f in .DS_Store .VolumeIcon.icns .background/background.png HeyKiki.app Applications; do
  [ -e "$CHECK/$f" ] || { rm -f "$DMG"; fail "the compressed DMG is missing $f"; }
done
hdiutil detach "$CHECK" -quiet
DEV=""
echo "Wrote $DMG (window ${WIN_W}×${WIN_H}, layout saved)"

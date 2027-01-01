#!/usr/bin/env bash
# Build a "drag to Applications" Skelf.dmg from Skelf.app.
#
#   ./scripts/make-dmg.sh        # builds the app if needed, then Skelf.dmg
#
# Produces a compressed disk image whose window shows Skelf.app on the left and an
# Applications alias on the right, over scripts/dmg-background.jpg (NASA's picture of the
# Andromeda galaxy) — so a user just drags Skelf onto Applications to install. Self-contained:
# only needs hdiutil + Finder (no create-dmg).
#
# The picture begins in the color of Finder's title bar in the dark look (#1E1E1E), so the two are one
# surface. Finder takes one picture only: in the light look the bar above it is white. It writes the
# names in black whenever a window has a picture, 19 points under an icon's box, where the icon's own
# shadow falls: the icons say enough. The picture has twice as many dots as the window has points, and
# says so (144 dpi).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/Skelf.app"
NAME="Skelf"
VOL="Skelf"
DMG="$ROOT/$NAME.dmg"
BG="$ROOT/scripts/dmg-background.jpg"
MOUNT="/Volumes/$VOL"

STAGE="$(mktemp -d)/stage"
RW="$(mktemp -u).dmg"

cleanup() {
    hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
    rm -rf "$(dirname "$STAGE")" "$RW"
}
trap cleanup EXIT

# 1. Make sure the app exists.
[ -d "$APP" ] || "$ROOT/build.sh"

# 2. Stage the contents: the app, an Applications drop target, and the background.
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/$NAME.app"
ln -s /Applications "$STAGE/Applications"
mkdir "$STAGE/.background"
cp "$BG" "$STAGE/.background/background.jpg"

# 3. Create a writable image and mount it (give it slack space for the .DS_Store).
rm -f "$RW" "$DMG"
hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
hdiutil create -srcfolder "$STAGE" -volname "$VOL" -fs HFS+ \
    -format UDRW -ov "$RW" >/dev/null 2>&1
hdiutil attach "$RW" -readwrite -noautoopen -mountpoint "$MOUNT" >/dev/null 2>&1
sleep 1
chflags hidden "$MOUNT/.background" 2>/dev/null || true

# 4. Lay out the window with Finder: 720 × 460 points under a title bar of 32. Finder can miss the
# first try while the window is still opening, so look whether it took.
osascript <<APPLESCRIPT
tell application "Finder"
    set theDisk to disk "$VOL"
    repeat 5 times
        open theDisk
        delay 1
        set theWindow to container window of theDisk
        set current view of theWindow to icon view
        set toolbar visible of theWindow to false
        set statusbar visible of theWindow to false
        set bounds of theWindow to {240, 150, 960, 642}
        set vo to icon view options of theWindow
        set arrangement of vo to not arranged
        set icon size of vo to 176
        set text size of vo to 13
        set background picture of vo to file ".background:background.jpg" of theDisk
        set position of item "$NAME.app" of theWindow to {180, 206}
        set position of item "Applications" of theWindow to {540, 206}
        update theDisk without registering applications
        delay 2
        if bounds of theWindow is {240, 150, 960, 642} and icon size of vo is 176 then exit repeat
    end repeat
end tell
APPLESCRIPT
# NOTE: do NOT close the Finder window before detaching — on macOS 15/26 closing it
# resets the saved icon positions / bounds in .DS_Store. Detaching with it open persists.

# The disk shows Skelf's icon. After Finder, which throws the file away while it lays the window out.
# SetFile comes with Xcode, which building needs anyway.
cp "$ROOT/Resources/Skelf.icns" "$MOUNT/.VolumeIcon.icns"
xcrun SetFile -a C "$MOUNT" 2>/dev/null || true

sync; sleep 1

# 5. Detach (with retries — the volume is often briefly busy) and compress.
for _ in 1 2 3 4 5; do hdiutil detach "$MOUNT" >/dev/null 2>&1 && break || sleep 1; done
hdiutil detach "$MOUNT" -force >/dev/null 2>&1 || true
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null

# 6. Checksum, so a release can publish Skelf.dmg + SHA256SUMS for users to verify the download.
( cd "$ROOT" && shasum -a 256 "$(basename "$DMG")" > SHA256SUMS )

echo "Built $DMG"
echo "Wrote $ROOT/SHA256SUMS"

#!/bin/bash
# Regenerates the .dmg window layout: Resources/DMG/background.tiff (from scripts/dmg-background.swift)
# and Resources/DMG/dmg-layout.dsstore, the Finder .DS_Store that sets the window size, the
# background picture and the icon positions. Run it on a Mac with a GUI session after changing
# the background or the positions; the release workflow only copies the committed files
# (scripts/package.sh), so CI never drives Finder.
# Usage: ./build.sh && scripts/make-dmg-layout.sh
# The first run asks for permission to control Finder (System Settings → Privacy & Security → Automation).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="Bellcote.app"
# The .DS_Store points at the background through the volume name, so it must match package.sh.
VOLNAME="Bellcote"
DMG_DIR="Resources/DMG"
# Window content size and icon centres; keep in step with scripts/dmg-background.swift.
WIDTH=660
HEIGHT=400
# Height of a Finder window's title bar on macOS 26 with the toolbar hidden.
TITLEBAR=32
APP_POS="180, 180"
LINK_POS="480, 180"

[[ -d "$APP" ]] || { echo "❌ $APP not found; run ./build.sh first." >&2; exit 1; }
if [[ -d "/Volumes/$VOLNAME" ]]; then
    echo "❌ /Volumes/$VOLNAME is already mounted; eject it first." >&2
    exit 1
fi

# A fixed, neutral path: Finder stores where the image was in the .DS_Store, which ships in the dmg.
WORK="/tmp/bellcote-dmg-layout"
rm -rf "$WORK"
mkdir -p "$WORK"
MOUNT=""
cleanup() {
    [[ -n "$MOUNT" ]] && hdiutil detach -quiet "$MOUNT" 2>/dev/null || true
    rm -rf "$WORK"
}
trap cleanup EXIT

mkdir -p "$DMG_DIR"
swift scripts/dmg-background.swift "$WORK"
tiffutil -cathidpicheck "$WORK/background.png" "$WORK/background@2x.png" -out "$DMG_DIR/background.tiff"

STAGE="$WORK/stage"
mkdir -p "$STAGE/.background"
ditto "$APP" "$STAGE/$APP"
ln -s /Applications "$STAGE/Applications"
cp "$DMG_DIR/background.tiff" "$STAGE/.background/background.tiff"
hdiutil create -volname "$VOLNAME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$WORK/layout.dmg" >/dev/null
# Without -nobrowse so Finder sees the volume.
hdiutil attach -readwrite -noautoopen "$WORK/layout.dmg" >/dev/null
MOUNT="/Volumes/$VOLNAME"
[[ -d "$MOUNT" ]] || { echo "❌ The image did not mount at $MOUNT." >&2; exit 1; }

osascript <<OSA
tell application "Finder"
    with timeout of 60 seconds
        tell disk "$VOLNAME"
            open
            set w to container window
            set current view of w to icon view
            set toolbar visible of w to false
            set statusbar visible of w to false
            set pathbar visible of w to false
            set opts to icon view options of w
            set arrangement of opts to not arranged
            set icon size of opts to 128
            set text size of opts to 13
            set background picture of opts to file ".background:background.tiff"
            set position of item "$APP" of w to {$APP_POS}
            set position of item "Applications" of w to {$LINK_POS}
            -- The bounds include the title bar, so add it to the content height.
            set the bounds of w to {200, 120, 200 + $WIDTH, 120 + $HEIGHT + $TITLEBAR}
            update without registering applications
            delay 2
            close
            open
            delay 2
            close
        end tell
    end timeout
end tell
OSA

# Finder writes .DS_Store lazily, and an early one holds no layout yet. Wait for the icon
# positions (Iloc), the window settings (bwsp) and the background (icvp) to appear in it.
has_layout() {
    [[ -f "$MOUNT/.DS_Store" ]] && grep -aq Iloc "$MOUNT/.DS_Store" \
        && grep -aq bwsp "$MOUNT/.DS_Store" && grep -aq icvp "$MOUNT/.DS_Store"
}
for _ in {1..60}; do has_layout && break; sleep 0.5; done
sync
has_layout || { echo "❌ Finder did not save the layout to .DS_Store." >&2; exit 1; }
cp "$MOUNT/.DS_Store" "$DMG_DIR/dmg-layout.dsstore"
echo "✅ $DMG_DIR/background.tiff and $DMG_DIR/dmg-layout.dsstore"

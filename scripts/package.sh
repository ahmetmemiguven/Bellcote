#!/bin/bash
# Builds the distribution packages from Bellcote.app: dist/Bellcote-<version>.dmg and .zip
# Usage: scripts/package.sh <version> dmg   (drag-and-drop .dmg with an Applications link)
#        scripts/package.sh <version> zip   (.zip via ditto; make it after stapling the app)
# Signing and notarization are done by the release workflow, not here.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?version required, e.g. 1.2.3}"
KIND="${2:?dmg or zip}"
APP="Bellcote.app"
OUT="dist"
[[ -d "$APP" ]] || { echo "❌ $APP not found; run ./build.sh first." >&2; exit 1; }
mkdir -p "$OUT"

case "$KIND" in
    dmg)
        STAGE="$(mktemp -d)"
        trap 'rm -rf "$STAGE"' EXIT
        ditto "$APP" "$STAGE/$APP"
        ln -s /Applications "$STAGE/Applications"
        # Window layout made by scripts/make-dmg-layout.sh: background, size and icon positions.
        # The .DS_Store finds the background through the volume name, so -volname stays "Bellcote".
        mkdir -p "$STAGE/.background"
        cp Resources/DMG/background.tiff "$STAGE/.background/background.tiff"
        cp Resources/DMG/dmg-layout.dsstore "$STAGE/.DS_Store"
        rm -f "$OUT/Bellcote-$VERSION.dmg"
        hdiutil create -volname "Bellcote" -srcfolder "$STAGE" -fs HFS+ \
            -format UDZO -ov "$OUT/Bellcote-$VERSION.dmg"
        echo "✅ $OUT/Bellcote-$VERSION.dmg"
        ;;
    zip)
        rm -f "$OUT/Bellcote-$VERSION.zip"
        # Same as Finder's Compress: keeps the signature and extended attributes.
        ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/Bellcote-$VERSION.zip"
        echo "✅ $OUT/Bellcote-$VERSION.zip"
        ;;
    *) echo "Unknown package type: $KIND" >&2; exit 1 ;;
esac

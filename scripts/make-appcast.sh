#!/bin/bash
# Writes the Sparkle appcast (one item: this release) to stdout.
# Usage: scripts/make-appcast.sh <version> <build-number> <zip> [edSignature] > dist/appcast.xml
# edSignature is the EdDSA signature Sparkle's sign_update gives for the zip. A dry run leaves it
# empty; the item is then unsigned and Sparkle rejects it (it isn't published anyway).
#
# SUFeedURL points at .../releases/latest/download/appcast.xml: each release uploads its own
# appcast and GitHub serves the latest one, so it only needs the newest release.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?version required, e.g. 1.2.3}"
BUILD="${2:?build number required (CFBundleVersion)}"
ZIP="${3:?zip path required}"
SIGNATURE="${4:-}"
REPO_URL="${REPO_URL:-https://github.com/ahmetmemiguven/Bellcote}"
MIN_SYSTEM="26.0"

[[ -f "$ZIP" ]] || { echo "❌ $ZIP not found" >&2; exit 1; }
[[ "$BUILD" =~ ^[0-9]+$ ]] || { echo "❌ Invalid build number: $BUILD" >&2; exit 1; }
if [[ -n "$SIGNATURE" && ! "$SIGNATURE" =~ ^[A-Za-z0-9+/=]+$ ]]; then
    echo "❌ Invalid edSignature" >&2; exit 1
fi

LENGTH="$(wc -c < "$ZIP" | tr -d ' ')"
PUB_DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"
ZIP_NAME="$(basename "$ZIP")"
SIG_ATTR=""
[[ -n "$SIGNATURE" ]] && SIG_ATTR=" sparkle:edSignature=\"$SIGNATURE\""

cat <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Bellcote</title>
    <link>$REPO_URL</link>
    <description>Bellcote updates</description>
    <language>en</language>
    <item>
      <title>Bellcote $VERSION</title>
      <link>$REPO_URL/releases/tag/v$VERSION</link>
      <pubDate>$PUB_DATE</pubDate>
      <sparkle:version>$BUILD</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MIN_SYSTEM</sparkle:minimumSystemVersion>
      <enclosure url="$REPO_URL/releases/download/v$VERSION/$ZIP_NAME" length="$LENGTH" type="application/octet-stream"$SIG_ATTR/>
    </item>
  </channel>
</rss>
XML

#!/bin/bash
# Syncs Resources/Localization/Localizable.xcstrings with the strings the code uses.
# Usage: scripts/sync-strings.sh
# Existing translations are kept. Run it before every pull request; it must leave the catalog unchanged.
set -euo pipefail
cd "$(dirname "$0")/.."

CATALOG="Resources/Localization/Localizable.xcstrings"
[[ -f "$CATALOG" ]] || { echo "❌ $CATALOG not found." >&2; exit 1; }

# A fresh output directory each run also changes the compiler flags, which makes
# SwiftPM recompile every source file, so each one emits its .stringsdata.
STRINGSDATA="$(mktemp -d)"
trap 'rm -rf "$STRINGSDATA"' EXIT

echo "Building to collect localizable strings…"
swift build --scratch-path .build/l10n \
    -Xswiftc -emit-localized-strings \
    -Xswiftc -emit-localized-strings-path -Xswiftc "$STRINGSDATA"

# Only the app's own sources (Sources/Bellcote). Any other target keeps its strings in its own catalog.
shopt -s nullglob
APP_SOURCES="$(find Sources/Bellcote -name '*.swift' -exec basename {} .swift \;)"
FILES=()
for data in "$STRINGSDATA"/*.stringsdata; do
    grep -qxF "$(basename "$data" .stringsdata)" <<<"$APP_SOURCES" && FILES+=("$data")
done
[[ ${#FILES[@]} -gt 0 ]] || { echo "❌ The build emitted no .stringsdata files." >&2; exit 1; }

xcrun xcstringstool sync "$CATALOG" --stringsdata "${FILES[@]}"
echo "✅ Synced $CATALOG from ${#FILES[@]} source files."

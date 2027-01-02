#!/bin/bash
# Checks the build switches: a default build, a build with BELLCOTE_NO_SPARKLE, BELLCOTE_NO_DONATION,
# BELLCOTE_NO_PRIVATE_API and BUNDLE_ID, a default build again (no cache bleed between them) and a build with an Extras/
# target. Runs in a temp copy of the working tree, so the checkout and its Bellcote.app are untouched.
#
#   bash scripts/test-build-variants.sh
set -euo pipefail

SRC="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
COPY="$WORK/bellcote"
# Tracked and new (not ignored) files that still exist, without an Extras folder. The list is
# filtered here because openrsync ignores --exclude for --files-from paths.
mkdir -p "$COPY"
git -C "$SRC" ls-files -z --cached --others --exclude-standard \
    | while IFS= read -r -d '' f; do
        [[ "$f" == Extras/* ]] && continue
        [[ -e "$SRC/$f" || -L "$SRC/$f" ]] && printf '%s\0' "$f"
      done \
    | rsync -a --from0 --files-from=- "$SRC"/ "$COPY"/
[[ ! -e "$COPY/Extras" ]] || { echo "FAIL - Extras was copied"; exit 1; }
cd "$COPY"
cp Package.resolved "$WORK/Package.resolved.orig"

FAILS=0
ok()   { echo "ok   - $1"; }
fail() { echo "FAIL - $1"; FAILS=$((FAILS + 1)); }
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }

APP=Bellcote.app
PLIST="$APP/Contents/Info.plist"
BIN="$APP/Contents/MacOS/Bellcote"
build() { env "$@" ./build.sh --debug > "$WORK/build.log" 2>&1 || { tail -30 "$WORK/build.log"; echo "FAIL - build ($*)"; exit 1; }; }

default_checks() {
    check "$1: Sparkle is embedded"        '[[ -d "$APP/Contents/Frameworks/Sparkle.framework" ]]'
    check "$1: default bundle ID"          '[[ "$(plutil -extract CFBundleIdentifier raw "$PLIST")" == io.github.ahmetmemiguven.bellcote ]]'
    check "$1: donation link is built in"  'LC_ALL=C grep -q "buymeacoffee.com/" "$BIN"'
    check "$1: active look methods are built in" 'LC_ALL=C grep -q "_hasActiveAppearance" "$BIN"'
}

build
default_checks "default"
check "default: no extras target is linked" '! nm "$BIN" | grep -c BellcoteExtras >/dev/null'

build BELLCOTE_NO_SPARKLE=1 BELLCOTE_NO_DONATION=1 BELLCOTE_NO_PRIVATE_API=1 BUNDLE_ID=io.github.example.variant
check "variant: Package.resolved is kept"   'cmp -s Package.resolved "$WORK/Package.resolved.orig"'
check "variant: no Sparkle.framework"       '[[ ! -d "$APP/Contents/Frameworks/Sparkle.framework" ]]'
check "variant: binary does not link Sparkle" '! otool -L "$BIN" | grep -c Sparkle >/dev/null'
check "variant: no SUFeedURL"               '! plutil -extract SUFeedURL raw "$PLIST" >/dev/null 2>&1'
check "variant: bundle ID override"         '[[ "$(plutil -extract CFBundleIdentifier raw "$PLIST")" == io.github.example.variant ]]'
check "variant: no donation link"           '! LC_ALL=C grep -q "buymeacoffee.com/" "$BIN"'
check "variant: no private AppKit methods"  '! LC_ALL=C grep -q "_hasActiveAppearance" "$BIN"'
check "variant: signature verifies"         'codesign --verify --deep --strict "$APP" 2>/dev/null'

build
default_checks "default again"

mkdir -p Extras/Sources
cat > Extras/Sources/Extras.swift <<'SWIFT'
import AppAccess

public enum Extras {
    @MainActor public static func makeAccessProvider() -> AccessProvider { OpenAccess() }
}
SWIFT
build
check "extras: the extras target is linked" 'nm "$BIN" | grep -c BellcoteExtras >/dev/null'
default_checks "extras"

echo
if (( FAILS > 0 )); then echo "$FAILS check(s) failed"; exit 1; fi
echo "all checks passed"

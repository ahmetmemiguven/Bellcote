#!/bin/bash
# Checks a release build the way a user's Mac will: signature, hardened runtime, notarization ticket,
# Gatekeeper and the Info.plist keys the updater needs. Run it on the files a release produced
# before announcing it (or on a local Developer ID build):
#   scripts/verify-release.sh dist/Bellcote-1.0.0.dmg
#   scripts/verify-release.sh Bellcote.app
# Exits non-zero at the end if any check failed.
set -uo pipefail

TARGET="${1:?path to Bellcote.app or a Bellcote .dmg}"
BUNDLE_ID="io.github.ahmetmemiguven.bellcote"
FAILED=0
pass() { echo "✅ $1"; }
fail() { echo "❌ $1"; FAILED=1; }

check_app() {
    local app="$1"
    local plist="$app/Contents/Info.plist"
    echo "— $app"

    codesign --verify --deep --strict "$app" 2>/dev/null && pass "signature is valid" || fail "signature is invalid (codesign --verify --deep --strict)"

    local info; info="$(codesign -dvv "$app" 2>&1)"
    grep -q "^Authority=Developer ID Application" <<<"$info" && pass "signed with a Developer ID Application certificate" \
        || fail "not signed with Developer ID (ad-hoc or development builds can't be notarized)"
    grep -Eq "flags=.*runtime" <<<"$info" && pass "hardened runtime is on" || fail "hardened runtime is off"
    grep -q "^Timestamp=" <<<"$info" && pass "has a secure timestamp" || fail "no secure timestamp"

    if codesign -d --entitlements - --xml "$app" 2>/dev/null | grep -q "get-task-allow"; then
        fail "has the get-task-allow entitlement (debug builds only)"
    else
        pass "no debug entitlements"
    fi

    xcrun stapler validate "$app" >/dev/null 2>&1 && pass "notarization ticket is stapled to the app" \
        || fail "no stapled notarization ticket on the app"
    local gk; gk="$(spctl --assess --type execute -vv "$app" 2>&1)"
    grep -q "source=Notarized Developer ID" <<<"$gk" && pass "Gatekeeper accepts it as notarized" \
        || fail "Gatekeeper doesn't accept it as notarized: $(head -1 <<<"$gk")"

    local id; id="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$plist" 2>/dev/null)"
    [[ "$id" == "$BUNDLE_ID" ]] && pass "bundle identifier is $BUNDLE_ID" || fail "bundle identifier is '$id', expected $BUNDLE_ID"
    /usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$plist" >/dev/null 2>&1 && pass "Sparkle public key is set" \
        || fail "no SUPublicEDKey: this build can't install updates"
    local version build
    version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist" 2>/dev/null)"
    build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist" 2>/dev/null)"
    echo "ℹ️  version $version (build $build), architectures: $(lipo -archs "$app/Contents/MacOS/Bellcote" 2>/dev/null)"
}

case "$TARGET" in
    *.dmg)
        codesign --verify "$TARGET" 2>/dev/null && pass "dmg signature is valid" || fail "dmg is not signed"
        xcrun stapler validate "$TARGET" >/dev/null 2>&1 && pass "notarization ticket is stapled to the dmg" \
            || fail "no stapled notarization ticket on the dmg"
        spctl --assess --type open --context context:primary-signature -vv "$TARGET" 2>&1 | grep -q "source=Notarized Developer ID" \
            && pass "Gatekeeper accepts the dmg" || fail "Gatekeeper doesn't accept the dmg"
        MOUNT="$(mktemp -d)"
        hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT" "$TARGET" >/dev/null || { fail "couldn't open the dmg"; exit 1; }
        trap 'hdiutil detach -quiet "$MOUNT"' EXIT
        [[ -L "$MOUNT/Applications" ]] && pass "has the Applications link" || fail "no Applications link"
        if [[ -d "$MOUNT/Bellcote.app" ]]; then check_app "$MOUNT/Bellcote.app"; else fail "no Bellcote.app in the dmg"; fi
        ;;
    *.app) check_app "$TARGET" ;;
    *) echo "Give a .app or a .dmg" >&2; exit 2 ;;
esac

if [[ "$FAILED" == 0 ]]; then echo "All checks passed."; else echo "Some checks failed."; exit 1; fi

#!/bin/bash
# Builds Bellcote.app. Usage: ./build.sh            (release build)
#                             ./build.sh --debug    (debug build: Web Inspector + developer eval tool)
#                             ./build.sh --bench    (optimized build with the developer tools, for measuring)
#                             ./build.sh --install  (build and copy to /Applications)
# To open a debug build with an eval folder:
#   open --env BELLCOTE_DEV_EVAL_DIR=<folder> Bellcote.app
#
# Environment variables (all optional; the release workflow sets them):
#   VERSION=1.2.3        CFBundleShortVersionString (default 1.0)
#   BUILD_NUMBER=42      CFBundleVersion (default 1)
#   UNIVERSAL=1          build a universal arm64 + x86_64 binary
#   SIGN_IDENTITY="..."  signing identity; "-" means ad-hoc. A "Developer ID Application"
#                        identity also gets the hardened runtime and a secure timestamp,
#                        which notarization requires.
#   SPARKLE_PUBLIC_ED_KEY=...  Sparkle EdDSA public key (SUPublicEDKey). Without it the
#                        updater is off in this build (local builds).
#   SPARKLE_FEED_URL=... appcast URL (default: appcast.xml of the latest GitHub release)
#   BUNDLE_ID=...        CFBundleIdentifier (default io.github.ahmetmemiguven.bellcote)
#   BELLCOTE_NO_SPARKLE=1   build without Sparkle (no updater, no SU* keys, no framework)
#   BELLCOTE_NO_DONATION=1  build without the donation link
#   BELLCOTE_NO_PRIVATE_API=1  build with public API only, without private AppKit methods
set -euo pipefail
cd "$(dirname "$0")"

# English is the source and development region.
LANGUAGES=(en tr)

CONF=(-c release)
DEBUG=0
INSTALL=0
for arg in "$@"; do
    case "$arg" in
        --debug)   CONF=(-c debug); DEBUG=1 ;;
        --bench)   CONF=(-c release -Xswiftc -DDEBUG); DEBUG=1 ;;
        --install) INSTALL=1 ;;
        *) echo "Unknown option: $arg" >&2; exit 1 ;;
    esac
done

# The default must match AppIdentity.defaultBundleID and Casks/bellcote.rb.
BUNDLE_ID="${BUNDLE_ID:-io.github.ahmetmemiguven.bellcote}"
NO_SPARKLE="${BELLCOTE_NO_SPARKLE:-0}"
export BELLCOTE_NO_SPARKLE="$NO_SPARKLE" BELLCOTE_NO_DONATION="${BELLCOTE_NO_DONATION:-0}"
export BELLCOTE_NO_PRIVATE_API="${BELLCOTE_NO_PRIVATE_API:-0}"
# Package.swift reads these switches (and whether Extras/Sources exists), so every combination other
# than the plain build gets its own scratch path.
VARIANT=""
SCRATCH=".build"
[[ "$NO_SPARKLE" == 1 ]] && VARIANT+="-nosparkle"
[[ "$BELLCOTE_NO_DONATION" == 1 ]] && VARIANT+="-nodonation"
[[ "$BELLCOTE_NO_PRIVATE_API" == 1 ]] && VARIANT+="-noprivateapi"
[[ -d Extras/Sources ]] && VARIANT+="-extras"
if [[ -n "$VARIANT" ]]; then
    SCRATCH=".build-variants/${VARIANT#-}"
    CONF+=(--scratch-path "$SCRATCH")
fi
# The shared manifest cache is keyed by the manifest's text, not by whether Extras/Sources exists, so a
# build after adding or removing that folder would reuse a stale manifest. Keep it inside the scratch path.
CONF+=(--manifest-cache local)
VERSION="${VERSION:-1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
if [[ "${UNIVERSAL:-0}" == 1 ]]; then
    CONF+=(--arch arm64 --arch x86_64)
fi

# Without Sparkle, SwiftPM resolves an empty graph and rewrites the tracked Package.resolved without
# the Sparkle pin; put the committed file back afterwards, even if the build fails.
if [[ "$NO_SPARKLE" == 1 && -f Package.resolved ]]; then
    RESOLVED_BACKUP="$(mktemp)"
    cp Package.resolved "$RESOLVED_BACKUP"
    trap 'cp "$RESOLVED_BACKUP" Package.resolved; rm -f "$RESOLVED_BACKUP"' EXIT
fi
swift build "${CONF[@]}"
BIN_DIR="$(swift build "${CONF[@]}" --show-bin-path)"

APP="Bellcote.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/Bellcote" "$APP/Contents/MacOS/Bellcote"
# Resource bundles of SwiftPM targets (only an extras target has one). They go into Contents/Resources;
# nothing may sit next to Contents without breaking the signature.
for bundle in "$BIN_DIR"/*.bundle; do
    [[ -d "$bundle" ]] && ditto "$bundle" "$APP/Contents/Resources/$(basename "$bundle")"
done

if [[ "$NO_SPARKLE" != 1 ]]; then
    SPARKLE_SRC="$BIN_DIR/Sparkle.framework"
    if [[ ! -d "$SPARKLE_SRC" ]]; then
        SPARKLE_SRC="$(find "$SCRATCH/artifacts" -type d -path '*macos-arm64_x86_64/Sparkle.framework' -print -quit 2>/dev/null || true)"
    fi
    [[ -d "$SPARKLE_SRC" ]] || { echo "❌ Sparkle.framework not found (did swift build download the package?)" >&2; exit 1; }
    mkdir -p "$APP/Contents/Frameworks"
    ditto "$SPARKLE_SRC" "$APP/Contents/Frameworks/Sparkle.framework"
    SPARKLE_FW="$APP/Contents/Frameworks/Sparkle.framework"
    SPARKLE_VER="$SPARKLE_FW/Versions/$(readlink "$SPARKLE_FW/Versions/Current" || echo B)"
    # Sparkle's XPC services are only for sandboxed apps; Bellcote isn't sandboxed, so drop them (less code to sign).
    rm -rf "$SPARKLE_VER/XPCServices" "$SPARKLE_FW/XPCServices"
    if ! grep -q "path @executable_path/../Frameworks " <<<"$(otool -l "$APP/Contents/MacOS/Bellcote")"; then
        install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/Bellcote"
    fi
fi

cp THIRD_PARTY_NOTICES.md LICENSE "$APP/Contents/Resources/"

for f in Resources/StatusIcon*.png; do
    if [[ -e "$f" ]]; then cp "$f" "$APP/Contents/Resources/"; fi
done

# Demo mode's sample images (docs/SCREENSHOTS.md). The code that reads them is DEBUG only.
if [[ "$DEBUG" == 1 ]]; then
    mkdir -p "$APP/Contents/Resources/Demo"
    cp Resources/Demo/*.png Resources/Demo/*.jpg "$APP/Contents/Resources/Demo/"
fi

# xcstringstool writes nothing for a language without translations or plurals (English),
# so create every .lproj directory so the bundle still lists the language.
for catalog in Localizable InfoPlist; do
    xcrun xcstringstool compile "Resources/Localization/$catalog.xcstrings" \
        --output-directory "$APP/Contents/Resources"
done
LOCALIZATIONS_ENTRY=""
for lang in "${LANGUAGES[@]}"; do
    mkdir -p "$APP/Contents/Resources/$lang.lproj"
    LOCALIZATIONS_ENTRY+="<string>${lang}</string>"
done

ICON_SRC="$PWD/Resources/AppIcon/AppIcon.icon"
if [[ -d "$ICON_SRC" ]]; then
    xcrun actool --compile "$PWD/$APP/Contents/Resources" --app-icon AppIcon \
        --platform macosx --minimum-deployment-target 26.0 \
        --output-partial-info-plist "$(mktemp -d)/AppIcon.plist" \
        --output-format human-readable-text "$ICON_SRC" >/dev/null
fi

SPARKLE_FEED_URL="${SPARKLE_FEED_URL:-https://github.com/ahmetmemiguven/Bellcote/releases/latest/download/appcast.xml}"
SU_PUBLIC_KEY_ENTRY=""
if [[ -n "${SPARKLE_PUBLIC_ED_KEY:-}" && "$NO_SPARKLE" != 1 ]]; then
    [[ "$SPARKLE_PUBLIC_ED_KEY" =~ ^[A-Za-z0-9+/=]+$ ]] || { echo "❌ SPARKLE_PUBLIC_ED_KEY is not base64" >&2; exit 1; }
    SU_PUBLIC_KEY_ENTRY="    <key>SUPublicEDKey</key>             <string>${SPARKLE_PUBLIC_ED_KEY}</string>"
fi
# Sparkle is opt-in: automatic checks start off, Sparkle never asks, and the user can turn them on. No system profile.
SU_ENTRIES="    <key>SUFeedURL</key>                 <string>${SPARKLE_FEED_URL}</string>
    <key>SUEnableAutomaticChecks</key>   <false/>
    <key>SUEnableSystemProfiling</key>   <false/>
${SU_PUBLIC_KEY_ENTRY}"
[[ "$NO_SPARKLE" == 1 ]] && SU_ENTRIES=""

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>        <string>${BUNDLE_ID}</string>
    <key>CFBundleName</key>              <string>Bellcote</string>
    <key>CFBundleDisplayName</key>       <string>Bellcote</string>
    <key>CFBundleDevelopmentRegion</key> <string>en</string>
    <key>CFBundleLocalizations</key>     <array>${LOCALIZATIONS_ENTRY}</array>
    <key>CFBundleExecutable</key>        <string>Bellcote</string>
    <key>CFBundlePackageType</key>       <string>APPL</string>
    <key>CFBundleIconFile</key>          <string>AppIcon</string>
    <key>CFBundleIconName</key>          <string>AppIcon</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key>           <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>    <string>26.0</string>
    <key>LSUIElement</key>               <true/>
    <key>NSHighResolutionCapable</key>   <true/>
    <key>NSMicrophoneUsageDescription</key><string>Bellcote uses the microphone only while you record a voice message.</string>
${SU_ENTRIES}
</dict>
</plist>
PLIST

# Signing is required for launch at login (SMAppService). An ad-hoc identity changes with every
# build, so the Keychain (WebKit's WebCrypto key) asks for access again each time; prefer a
# stable development certificate when there is one.
SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null \
    | sed -n 's/.*"\(Apple Development:[^"]*\)".*/\1/p' | head -1)}"
SIGN_FLAGS=()
if [[ "$SIGN_IDENTITY" == "Developer ID Application"* ]]; then
    # Notarization requires the hardened runtime and a secure timestamp.
    SIGN_FLAGS=(--options runtime --timestamp)
elif [[ -z "$SIGN_IDENTITY" ]]; then
    echo "⚠️ No development certificate, signing ad-hoc (the Keychain may ask for access after every build)."
    SIGN_IDENTITY="-"
fi
# ${a[@]+...}: macOS's bash 3.2 treats an empty array as unbound under set -u.
sign() { codesign --force ${SIGN_FLAGS[@]+"${SIGN_FLAGS[@]}"} --sign "$SIGN_IDENTITY" "$@"; }

# Inside out: Sparkle's helpers, then the framework, then the app.
if [[ "$NO_SPARKLE" != 1 ]]; then
    sign "$SPARKLE_VER/Autoupdate"
    sign "$SPARKLE_VER/Updater.app"
    sign "$SPARKLE_FW"
fi
sign --entitlements Resources/Bellcote.entitlements "$APP"

if [[ "$INSTALL" == 1 ]]; then
    pkill -x Bellcote 2>/dev/null || true
    # Calling open before the old process has fully quit fails with LaunchServices error -609.
    for _ in {1..20}; do pgrep -x Bellcote >/dev/null || break; sleep 0.25; done
    rm -rf "/Applications/$APP"
    cp -R "$APP" /Applications/
    # LaunchServices may not know the new copy yet (-600/-609), so retry.
    for _ in {1..10}; do
        open "/Applications/$APP" 2>/dev/null && break
        sleep 0.5
    done
    if pgrep -x Bellcote >/dev/null || { sleep 1; pgrep -x Bellcote >/dev/null; }; then
        echo "✅ Installed and opened /Applications/$APP."
    else
        echo "⚠️ Installed /Applications/$APP but could not open it; open it manually."
    fi
else
    echo "✅ $APP is ready. To open it: open $APP"
fi

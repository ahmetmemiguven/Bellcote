#!/bin/bash
# Submits one file (a .zip of the app, or a signed .dmg) to Apple's notary service, waits for
# the verdict and prints Apple's log if it is rejected. Used by the release workflow:
#   scripts/notarize.sh "$RUNNER_TEMP/Bellcote-notarize.zip"
#   scripts/notarize.sh dist/Bellcote-1.2.3.dmg
# Credentials come from the environment, as the release workflow sets them:
#   NOTARY=api-key   APPLE_API_KEY_P8_BASE64, APPLE_API_KEY_ID, APPLE_API_ISSUER_ID
#   NOTARY=apple-id  APPLE_ID, APPLE_APP_SPECIFIC_PASSWORD, APPLE_TEAM_ID
# Stapling is left to the caller, because a .zip can't be stapled (its app is).
set -euo pipefail

FILE="${1:?file to notarize}"
TMP="${RUNNER_TEMP:-$(mktemp -d)}"

case "${NOTARY:-}" in
    api-key)
        KEY="$TMP/AuthKey_$APPLE_API_KEY_ID.p8"
        trap 'rm -f "$KEY"' EXIT
        ( umask 077; echo "$APPLE_API_KEY_P8_BASE64" | base64 --decode > "$KEY" )
        AUTH=(--key "$KEY" --key-id "$APPLE_API_KEY_ID" --issuer "$APPLE_API_ISSUER_ID")
        ;;
    apple-id)
        AUTH=(--apple-id "$APPLE_ID" --password "$APPLE_APP_SPECIFIC_PASSWORD" --team-id "$APPLE_TEAM_ID")
        ;;
    *) echo "::error title=No notarization credentials::NOTARY is '${NOTARY:-}', expected api-key or apple-id." >&2; exit 1 ;;
esac

OUT="$TMP/notary-$(basename "$FILE").json"
xcrun notarytool submit "$FILE" "${AUTH[@]}" --wait --timeout 45m --output-format json | tee "$OUT" || true
STATUS="$(grep -o '"status" *: *"[^"]*"' "$OUT" | tail -1 | sed 's/.*"\([^"]*\)"$/\1/' || true)"
ID="$(grep -o '"id" *: *"[^"]*"' "$OUT" | tail -1 | sed 's/.*"\([^"]*\)"$/\1/' || true)"
if [[ "$STATUS" != Accepted ]]; then
    echo "::error title=Notarization failed::Apple returned status '$STATUS' for $(basename "$FILE"). The log follows."
    [[ -n "$ID" ]] && xcrun notarytool log "$ID" "${AUTH[@]}" || true
    exit 1
fi
echo "✅ $(basename "$FILE") is notarized (submission $ID)"

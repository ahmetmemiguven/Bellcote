#!/bin/bash
# Writes Casks/bellcote.rb with the given version and .dmg sha256 to stdout.
# Usage: scripts/update-cask.sh 1.2.3 <sha256> > Casks/bellcote.rb.new
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?version required, e.g. 1.2.3}"
SHA256="${2:?.dmg sha256 required}"
[[ "$SHA256" =~ ^[0-9a-f]{64}$ ]] || { echo "❌ Invalid sha256: $SHA256" >&2; exit 1; }

sed -E \
    -e "s/^  version \"[^\"]*\"/  version \"$VERSION\"/" \
    -e "s/^  sha256 \"[^\"]*\"/  sha256 \"$SHA256\"/" \
    Casks/bellcote.rb

#!/usr/bin/env bash
# The connect page is the phone apps' own: copy it from a RIVER checkout.
#
#   scripts/sync-connect-page.sh ~/path/to/river
set -euo pipefail
cd "$(dirname "$0")/.."
SRC="${1:?path to the RIVER repo}/public/mobile/index.html"
cp "$SRC" web/index.html
echo "web/index.html updated from $SRC"

#!/usr/bin/env bash
# The macOS app bundle (RIVER ERP.app).
#
#   apps/desktop-rust/scripts/mac-app.sh
#   RIVER_APPLE_ASSOCIATED_DOMAINS=1 apps/desktop-rust/scripts/mac-app.sh
#       …with the Associated Domains entitlement (Apple Passwords inside the
#       app). PAID Apple Developer Program + a signing identity only: a free
#       Personal Team cannot sign it.
set -euo pipefail
cd "$(dirname "$0")/.."
ARGS=(--bundles app)
if [ "${RIVER_APPLE_ASSOCIATED_DOMAINS:-0}" = "1" ]; then
    ARGS+=(--config tauri.associated-domains.conf.json)
    echo "Associated Domains entitlement ON (paid Apple Developer Program required)"
fi
cargo tauri build "${ARGS[@]}"

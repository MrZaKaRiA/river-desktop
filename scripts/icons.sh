#!/usr/bin/env bash
# The desktop app's icons, from the owner's mark — never redrawn.
#
# assets/river-tile-bw.png is the master (a copy of the RIVER repo's
# resources/brand/river-tile-bw.png): the glass tile as drawn
# (rounded corners transparent) in black and white, its stray left/top rim
# cut — written by scripts/app-icon/render.cjs, so run that first when the
# artwork changes. `cargo tauri icon` resizes it into every size Windows,
# Linux and macOS ask for.
#
# Needs ImageMagick (`magick`) and the Tauri CLI (`cargo install tauri-cli --version '^2' --locked`).
set -euo pipefail
cd "$(dirname "$0")/.."
TILE="assets/river-tile-bw.png"
cargo tauri icon "$TILE" -o icons
# Phone sizes are the mobile apps' business (river-erp-ios, river-erp-android-cotlin): keep only the desktop set.
rm -rf icons/android icons/ios
echo "icons written to icons/"

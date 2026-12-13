#!/usr/bin/env bash
# The desktop app's icons, from the owner's mark — never redrawn.
#
# resources/brand/river-tile-bw.png is the master: the glass tile as drawn
# (rounded corners transparent) in black and white, its stray left/top rim
# cut — written by scripts/app-icon/render.cjs, so run that first when the
# artwork changes. `cargo tauri icon` resizes it into every size Windows,
# Linux and macOS ask for.
#
# Needs ImageMagick (`magick`) and the Tauri CLI (`cargo install tauri-cli --version '^2' --locked`).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(cd ../.. && pwd)"
TILE="$ROOT/resources/brand/river-tile-bw.png"
cargo tauri icon "$TILE" -o icons
# Phone sizes are the mobile apps' business (apps/mobile): keep only the desktop set.
rm -rf icons/android icons/ios
echo "icons written to apps/desktop-rust/icons"

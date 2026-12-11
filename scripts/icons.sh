#!/usr/bin/env bash
# The desktop app's icons, from the owner's mark — never redrawn.
#
# resources/brand/river-icon.png (1024 px, the glass tile as drawn, rounded
# corners transparent) is turned black-and-white exactly as
# scripts/app-icon/render.cjs does it (luminance, an S-curve for deep blacks
# and clean whites, its own transparency kept), then `cargo tauri icon`
# resizes that one master into every size Windows, Linux and macOS ask for.
#
# Needs ImageMagick (`magick`) and the Tauri CLI (`cargo install tauri-cli --version '^2' --locked`).
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(cd ../.. && pwd)"
ART="$ROOT/resources/brand/river-icon.png"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# The same command as render.cjs (« every icon is the owner's mark in black and white »).
magick "$ART" \( +clone -alpha extract \) \( -clone 0 -alpha off -colorspace Gray -sigmoidal-contrast 5,50% \) \
  -delete 0 +swap -compose CopyOpacity -composite "$TMP/river-icon-bw.png"

cargo tauri icon "$TMP/river-icon-bw.png" -o icons
# Phone sizes are the mobile apps' business (apps/mobile): keep only the desktop set.
rm -rf icons/android icons/ios
echo "icons written to apps/desktop-rust/icons"

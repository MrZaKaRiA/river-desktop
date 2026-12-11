#!/usr/bin/env bash
# Build the RIVER ERP iOS app — mobile/README.md.
#
#   mobile/ios/build-ios.sh                 Simulator build (no signing), installed in the booted Simulator
#   mobile/ios/build-ios.sh --device        signed build installed on the iPhone plugged in by USB
#                                           (needs DEVELOPMENT_TEAM in Config/Local.xcconfig, or a team
#                                            chosen once in Xcode › Signing & Capabilities)
#
# The build number follows the Android rule: days since 2026-01-01 × 100 + UTC hour.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
DAYS=$(( ( $(date -u +%s) - $(date -u -j -f %Y-%m-%d 2026-01-01 +%s) ) / 86400 ))
BUILD=$(( DAYS * 100 + 10#$(date -u +%H) ))
DERIVED="$HERE/build"
MODE=sim
for a in "$@"; do
    case "$a" in
        --device) MODE=device ;;
        *) echo "unknown option: $a" >&2; exit 2 ;;
    esac
done

cd "$HERE"
if [ "$MODE" = sim ]; then
    xcodebuild -project RiverERP.xcodeproj -scheme RiverERP -configuration Debug \
        -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DERIVED" \
        CURRENT_PROJECT_VERSION="$BUILD" build -quiet
    APP="$DERIVED/Build/Products/Debug-iphonesimulator/RiverERP.app"
    if xcrun simctl list devices booted | grep -q Booted; then
        xcrun simctl install booted "$APP"
        xcrun simctl launch booted "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")" >/dev/null
        echo "✓ installed and launched in the booted Simulator (build $BUILD)"
    else
        echo "✓ $APP (build $BUILD) — boot a Simulator to install it"
    fi
else
    xcodebuild -project RiverERP.xcodeproj -scheme RiverERP -configuration Release \
        -destination 'generic/platform=iOS' -derivedDataPath "$DERIVED" -allowProvisioningUpdates \
        CURRENT_PROJECT_VERSION="$BUILD" build -quiet
    APP="$DERIVED/Build/Products/Release-iphoneos/RiverERP.app"
    DEVICE="$(xcrun devicectl list devices 2>/dev/null | awk '/available \(paired\)|connected/ { if (match($0, /[0-9A-F]{8}-[0-9A-F]{16}|[0-9A-F]{8}-([0-9A-F]{4}-){3}[0-9A-F]{12}/)) { print substr($0, RSTART, RLENGTH); exit } }')"
    [ -n "$DEVICE" ] || { echo "No iPhone connected and trusted (plug it in, unlock it, « Trust »)." >&2; exit 1; }
    xcrun devicectl device install app --device "$DEVICE" "$APP"
    echo "✓ installed on $DEVICE (build $BUILD)"
fi

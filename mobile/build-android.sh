#!/usr/bin/env bash
# Build the RIVER ERP Android app (APK) — mobile/README.md.
#
#   mobile/build-android.sh            signed release APK (debug if no key)
#   mobile/build-android.sh --debug    debug APK (WebView inspectable from chrome://inspect)
#   mobile/build-android.sh --install  …and install it on the phone plugged in by USB (adb)
#
# No server is built in: the app asks for the RIVER address on first launch.
# Output: mobile/dist/river-erp-<version>.apk
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
ANDROID="$ROOT/android"
OUT="$ROOT/dist"
KEYS="${RIVER_ANDROID_KEYS:-$HOME/.river-android}"
MODE=release
INSTALL=0
for a in "$@"; do
    case "$a" in
        --debug) MODE=debug ;;
        --install) INSTALL=1 ;;
        *) echo "unknown option: $a" >&2; exit 2 ;;
    esac
done

# Gradle 8.14 runs on JDK 17–24; Capacitor 8 compiles for Java 21.
if [ -z "${JAVA_HOME:-}" ] || ! "$JAVA_HOME/bin/java" -version 2>&1 | grep -q '"21\.'; then
    for c in /opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home \
             "$(/usr/libexec/java_home -v 21 2>/dev/null || true)" \
             "/Applications/Android Studio.app/Contents/jbr/Contents/Home"; do
        if [ -n "$c" ] && [ -x "$c/bin/java" ]; then export JAVA_HOME="$c"; break; fi
    done
fi
[ -x "${JAVA_HOME:-}/bin/java" ] || { echo "JDK 21 needed: brew install openjdk@21" >&2; exit 1; }
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
[ -d "$ANDROID_HOME" ] || { echo "Android SDK not found at $ANDROID_HOME" >&2; exit 1; }
printf 'sdk.dir=%s\n' "$ANDROID_HOME" > "$ANDROID/local.properties"

# The release key, made once and kept outside the repo. Losing it means the
# next APK cannot update the installed app (uninstall + reinstall instead).
if [ "$MODE" = release ] && [ ! -f "$KEYS/keystore.properties" ]; then
    echo "→ creating the release signing key in $KEYS (keep a copy of this folder)"
    mkdir -p "$KEYS" && chmod 700 "$KEYS"
    PASS="$(openssl rand -base64 24 | tr -d '/+=' | cut -c1-24)"
    "$JAVA_HOME/bin/keytool" -genkeypair -v -keystore "$KEYS/river-release.jks" -alias river \
        -keyalg RSA -keysize 4096 -validity 10000 -storepass "$PASS" -keypass "$PASS" \
        -dname "CN=RIVER ERP, O=RIVER ERP, C=MA" >/dev/null 2>&1
    cat > "$KEYS/keystore.properties" <<PROPS
storeFile=river-release.jks
storePassword=$PASS
keyAlias=river
keyPassword=$PASS
PROPS
    chmod 600 "$KEYS/keystore.properties" "$KEYS/river-release.jks"
fi

echo "→ syncing the Capacitor project (www → the app's bundled page)"
cd "$ROOT"
[ -d node_modules/@capacitor/android ] || npm ci --no-audit --no-fund >/dev/null
npx cap sync android >/dev/null

# versionCode only ever grows, so each APK installs over the last one —
# including the 1.0.<n> builds made from the RIVER repo (n < 2000):
# days since 2026-01-01 × 100 + the UTC hour (e.g. 34315 on 10 Dec 2026, 15h).
# The iOS app's build number uses the same rule (ios/build-ios.sh).
DAYS=$(( ( $(date -u +%s) - $(date -u -j -f %Y-%m-%d 2026-01-01 +%s) ) / 86400 ))
COUNT=$(( DAYS * 100 + 10#$(date -u +%H) ))
NAME="1.1.$COUNT"
if [ "$MODE" = release ]; then TASK=assembleRelease; SUFFIX=""; else TASK=assembleDebug; SUFFIX="-debug"; fi
echo "→ gradle $TASK (version $NAME)"
cd "$ANDROID"
./gradlew -q "$TASK" -PriverVersionCode="$COUNT" -PriverVersionName="$NAME"

APK="$(ls -t "$ANDROID/app/build/outputs/apk/$MODE/"*.apk | head -1)"
mkdir -p "$OUT"
DEST="$OUT/river-erp-$NAME$SUFFIX.apk"
cp "$APK" "$DEST"
echo "✓ $DEST"

if [ "$INSTALL" = 1 ]; then
    command -v adb >/dev/null || { echo "adb not found (brew install --cask android-platform-tools)" >&2; exit 1; }
    adb install -r "$DEST"
    adb shell am start -n ma.river.erp/.MainActivity >/dev/null
    echo "✓ installed and launched"
fi

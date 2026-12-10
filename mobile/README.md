# RIVER ERP — the phone apps

Two apps around the same RIVER web app the browser gets. Neither is a second
app: they add what a web page cannot do on its own (widgets, Siri, downloads,
sharing, printing, notifications). No server is built into either. On first
launch each asks for the RIVER address, for example `erp.shi.co.ma` or
`riverdev.mrzakaria.com`. It checks that RIVER answers there (`/ready`), keeps
the address, and opens that server's own login page (user, password, 2FA).

| | Android (`android/`) | iPhone / iPad (`ios/`) |
|---|---|---|
| Built with | Capacitor 8 shell (Java) | native SwiftUI + UIKit, WKWebView (Xcode) |
| First launch | bundled connect page (`www/index.html`) | native connect screen (SwiftUI, Liquid Glass) |
| Change server | long-press the icon › « Changer de serveur », or under the sign-in | touch and hold the icon › « Changer de serveur », or under the sign-in |
| Safe areas | SystemBars injects `--safe-area-inset-*` | WKWebView `env(safe-area-inset-*)`, page is `viewport-fit=cover` |
| Bars follow the page's light/dark | yes | yes (status bar) |
| Back | predictive back walks the page's history | edge swipe walks the page's history |
| Widgets | RIVER (choose blocks), Agenda, Tâches, Échéances, Revenus, Trésorerie, Actions rapides | the same seven, every Home Screen size, plus Lock Screen (rectangular, circular, inline), StandBy |
| Light / dark / tinted / clear | DayNight + Material You themed icon | app icon in light, dark and tinted; widgets in full colour, tinted and clear |
| Extra | S Pen ink, hover, side button; DeX | Control Center « Rechercher dans RIVER », Siri / App Shortcuts (voice), Dynamic Type |
| Downloads | Downloads folder | Files › On My iPhone › RIVER ERP, opened in Quick Look |
| Share / print | share sheet / print dialog | share sheet / AirPrint |
| Notifications | a new alert while the app is open | the same (banner, Lock Screen, Watch) |

Both read the widget figures from `GET /api/mobile/home-widgets[/{key}]` with
the app's session (`MobileHomeWidgetsController` in the RIVER repo), so they
show only what the signed-in person may see. The page talks to both shells
through one bridge (`resources/js/lib/nativeShell.js`, `isRiverShell()`); the
iOS app answers the same `RiverShell` calls the Android plugin does.

## Android

```bash
cd mobile && npm ci          # once
./build-android.sh           # signed release APK → mobile/dist/river-erp-1.1.<n>.apk
./build-android.sh --debug   # debug APK (WebView inspectable at chrome://inspect)
./build-android.sh --install # …and install + launch it on the phone plugged in by USB
```

Needs JDK 21 (`brew install openjdk@21`) and the Android SDK in
`~/Library/Android/sdk` (platform 36).

**Version.** `1.1.<n>`, where n = days since 2026-01-01 × 100 + the UTC hour.
It only grows, so each APK installs over the last one, including the
`1.0.<commit count>` builds made earlier from the RIVER repo.

**Signing key.** It lives in `~/.river-android/` (`river-release.jks` and
`keystore.properties`), outside the repo and never committed. The first release
build creates it. Keep a copy: an APK signed with another key cannot update the
installed app.

## iOS

```bash
cd mobile/ios
./build-ios.sh            # Simulator build, installed in the booted Simulator
./build-ios.sh --device   # signed build, installed on the iPhone plugged in by USB
```

Or open `mobile/ios/RiverERP.xcodeproj` in Xcode and press Run.

- **Signing.** Put your team in `mobile/ios/Config/Local.xcconfig` (it is not
  committed): `DEVELOPMENT_TEAM = ABCDE12345`. Or pick the team once in Xcode ›
  RiverERP target › Signing & Capabilities. A free Apple ID works. Its apps
  expire after 7 days, then you run the build again. If `ma.river.erp` is taken
  on your team, add `RIVER_BUNDLE_ID = com.you.rivererp` there.
- **The iPhone.** Plug it in, unlock it, tap « Trust », and turn on Settings ›
  Privacy & Security › Developer Mode when iOS asks.
- iOS 26 or later (Liquid Glass). Builds with Xcode 26+.
- App icon and wordmark: `python3 mobile/ios/scripts/brand-assets.py`. It draws
  them from the Android app's own wordmark outlines (Inter Tight). The brand has
  no icon mark.

Layout of `ios/`:

```
App/        the app: AppDelegate, SceneDelegate, Shell/ (WKWebView + bridge), Screens/ (SwiftUI), Voice/ (Siri)
Widgets/    the widget extension: blocks, presets, quick actions, Lock Screen, Control Center
Shared/     both: SharedStore (Keychain group), RiverServer/RiverAPI, models, intents, wordmark, strings
Config/     Info.plists, entitlements, Base.xcconfig (+ your untracked Local.xcconfig)
```

The app and its widgets share the server, the session and the last figures
through a Keychain access group (`$(AppIdentifierPrefix)<bundle id>.shared`).
The session cookie is a credential, so it stays on this device and out of
backups. A Keychain group also works with free signing teams.

## Not done (yet)

- **Push while the app is closed.** On both phones this needs a push service
  (FCM, APNs) and a server-side sender. Neither exists yet, so alerts reach the
  phone only while RIVER is open.
- **Stores.** Android ships as an APK for direct install. iOS installs from
  Xcode onto your own devices; TestFlight and the App Store need a paid Apple
  Developer account and a review.

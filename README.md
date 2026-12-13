# RIVER ERP — desktop app (Windows, Linux)

The RIVER ERP desktop app, written in Rust with [Tauri 2](https://v2.tauri.app)
(a Rust core over the system webview: WebView2 on Windows, WebKitGTK on Linux,
WebKit on macOS). It opens your own RIVER server.

**Download:** [Releases](../../releases/latest): Windows (`-setup.exe` or
`.msi`), Linux (`.AppImage` or `.deb`).

**Mac:** there is one RIVER app for Mac, the native one with widgets, from
[river-erp-ios](https://github.com/MrZaKaRiA/river-erp-ios/releases/latest).
This project releases no Mac build, so the two never share the Mac's
`ma.river.erp` identity.

The other apps have their own repositories: iPhone, iPad and Mac with
widgets and Siri in `river-erp-ios`, Android in `river-erp-android-cotlin`.
The server is `river`.

## What it does

- **Your own server.** On first launch it asks for your RIVER address, the
  same page as the phone apps (`web/index.html`, a copy of the RIVER repo's
  `public/mobile/index.html`: `scripts/sync-connect-page.sh <river>` refreshes it). It checks that a RIVER server answers there (`/ready`),
  keeps the address (`server.json` in the app's config folder) and from then
  on opens it; your server's own login page does user, password and 2FA.
  Any address where RIVER runs is accepted: https or http, a name with or
  without a dot, an IP, a port, with or without a path (`src/server.rs`).
  Typed without a scheme it tries https, then http; redirects are followed
  and the address RIVER finally answers at is kept (`http://x` → `https://x`).
  RIVER is recognised by `/ready`, or by its sign-in page when `/ready` is
  blocked. TLS 1.2 and 1.3, with the system's certificate checks (rustls with
  the platform verifier). A refusal says why: nothing answers, it is not
  RIVER, or the certificate is not trusted. **RIVER › Changer de serveur**
  forgets it.
- **Unreachable server:** the « Serveur injoignable » page with *Réessayer* /
  *Changer d'adresse*.
- **External links** open in the default browser; mail, phone and WhatsApp
  links go to the system. Pages of your server stay in the app; a PDF or a
  page the app opens with `window.open` gets its own RIVER window.
- **The phone apps' bridge.** Your server's pages see the app as a RIVER
  shell (`window.Capacitor`, platform `desktop`, `src/bridge.rs`), so they
  use the same native paths as on Android and iOS: exports and PDFs saved
  to Downloads, PDFs printed through the system dialog (their own window on
  Windows and macOS, the default viewer on Linux), RIVER's notifications as
  desktop notifications, « Changer de serveur » in the profile menu and under
  the sign-in, and files shared with « Partager » saved to Downloads and shown
  in their folder (no share sheet every desktop has).
- **Downloads** (exports, PDFs) go to the Downloads folder, never over an
  existing file (`facture (1).pdf`…), and are shown in the file manager.
- **Printing:** the page's own print buttons, and **RIVER › Imprimer…**
  (Ctrl+P), which prints the current window.
- **Menus and shortcuts:** **Fichier › Nouveau** lists your Quick actions
  (Ctrl/⌘ N is the first), **Rechercher dans RIVER…** (Ctrl/⌘ K) opens the
  search palette, **Affichage › Précédent / Suivant** (Alt+←/→, ⌘[ / ⌘]).
- **Tray / menu-bar icon:** open RIVER, search, a new widget, change server,
  quit.
- **`rivererp://` links,** as on iOS: `rivererp://open?path=/treasury`,
  `rivererp://palette`, `rivererp://change-server`.
- **One window.** Launching it again brings the open window forward. Size and
  place are remembered.
- **Desktop widgets.** Neither Windows nor Linux has a widget surface an app
  can fill, so RIVER brings its own: **Widgets › Nouveau widget sur le
  bureau** opens a small frameless window you place anywhere. It can stay on
  top (pin), and you pick its blocks (trésorerie, tâches, échéances,
  agenda…, the same catalogue as the Android widgets). It reads
  `GET /api/mobile/home-widgets/{key}` from your server with the app's own
  session. The server composes every figure, so you see exactly what your
  dashboard shows you. It refreshes every 15 minutes, when a RIVER page
  loads, and on demand; offline it shows the last values. Clicking a block
  opens that page in the main window (without a reload). Widgets reopen
  where you left them. One block is the app's own: **Actions rapides**, your
  Quick actions tiles as the phone's Actions widget shows them.
- Menus in French, English or Arabic (system language).

**No auto-update:** RIVER has no release channel yet (no GitHub releases, no
update server). Once one exists, the Tauri updater plugin can be wired to it.

**Security:** each command is allowed only where a capability grants it
(`build.rs`'s app manifest). The widget commands belong to the bundled widget
windows. Your server gets one command, `river_shell`, granted at run time to
its exact origin and checked again on every call (the calling page's origin,
the window); on macOS also moving and zooming the window by the page's top
bar. A saved file opens by itself only if it is a document (PDF, image,
spreadsheet…), never a program. The connect page talks to the app with
`rivershell://` links, as on Android.

## Icons

`icons/` is the owner's mark (`resources/brand/river-icon.png`, never redrawn)
in black and white, from the tile `scripts/app-icon/render.cjs` writes
(`resources/brand/river-tile-bw.png`, the stray left/top rim cut). To
regenerate (run `node scripts/app-icon/render.cjs` first when the artwork
changes):

```bash
scripts/icons.sh
```

## macOS (development only, never released)

- **No title bar.** The window uses Tauri's overlay title bar
  (`TitleBarStyle::Overlay`, hidden title): the close/minimise/zoom buttons sit
  over the web app, whose own top bar is the only bar. A script injected on
  macOS only adds `river-desktop-mac` to `<html>`; `resources/css/app.css`
  gives the top bar 78 px of room for the buttons (the end side in a
  right-to-left language) and the same script starts the native drag on a
  mousedown on the bar's empty area (double click zooms). Those two window
  commands (`start_dragging`, `toggle_maximize`) are granted at run time to the
  person's own server origin only (`bridge::allow_server`), with the bridge.
- **Build:** `scripts/mac-app.sh` (= `cargo tauri build --bundles app`),
  or `cargo tauri build --bundles dmg` for the installer.
- **Signature.** Without the paid Apple Developer Program the app is signed
  ad hoc (`bundle.macOS.signingIdentity: "-"`): the whole bundle is sealed, so
  a downloaded copy is never reported « damaged ». It is not notarized, so on
  first launch macOS says it cannot verify it: **System Settings › Privacy &
  Security › Open Anyway** (once). `APPLE_SIGNING_IDENTITY` (a Developer ID)
  replaces the ad hoc signature once the paid program is joined; notarize then
  and the warning goes away.
- **Apple Passwords (logins, passwords, 2FA codes inside the app).** WKWebView
  only offers saved logins to an app that is signed with the *Associated
  Domains* entitlement, which a free Apple Personal Team cannot have. Until the
  paid Apple Developer Program is joined the app does not autofill from Apple
  Passwords (Safari and the installed web app do). Then:
  1. sign with the paid team's *Developer ID Application* identity
     (`APPLE_SIGNING_IDENTITY` for Tauri) and a provisioning profile that has
     the Associated Domains capability for `ma.river.erp`;
  2. build with `RIVER_APPLE_ASSOCIATED_DOMAINS=1 scripts/mac-app.sh`
     (adds `Entitlements.associated-domains.plist`: `webcredentials:` for the
     licensed client domains and their apex);
  3. set `RIVER_APPLE_TEAM_ID=<TEAMID>` in each server's `.env`, so it serves
     `/.well-known/apple-app-site-association`. Add a new client's domain to
     the plist before building for it.

## Build on Windows

Needs: [Rust](https://rustup.rs) (MSVC toolchain), Visual Studio Build Tools
("Desktop development with C++"), WebView2 (included in Windows 10/11).

```powershell
cargo install tauri-cli --version "^2" --locked
cd apps\desktop-rust
cargo tauri build --bundles msi,nsis
```

Installers: `target\release\bundle\msi\*.msi` and `target\release\bundle\nsis\*-setup.exe`
(per-user install; the WebView2 bootstrapper is downloaded if it is missing).

## Build on Linux (Debian/Ubuntu)

```bash
sudo apt install libwebkit2gtk-4.1-dev build-essential curl wget file libxdo-dev libssl-dev librsvg2-dev patchelf libayatana-appindicator3-dev
cargo install tauri-cli --version '^2' --locked
cargo tauri build --bundles appimage,deb
```

Installers: `target/release/bundle/appimage/*.AppImage` and `target/release/bundle/deb/*.deb`.

## Build without a Windows or Linux machine

`.github/workflows/build.yml` builds Windows and Linux on GitHub's
runners. It runs only when started: Actions → « build » → Run workflow (the
installers are in the run's artifacts), or by pushing a tag `vX.Y.Z`, which
also publishes them as that version's Release. The builds are unsigned. To sign, add the certificate as a repository secret
and wire it in the workflow; never commit it.

## Develop

```bash
cargo clippy --all-targets -- -D warnings && cargo test
RIVER_SERVER_URL=http://127.0.0.1:8000 cargo tauri dev   # debug builds only: opens a local server, http allowed
```

From a Mac you can also type-check the Windows target:
`PATH=/opt/homebrew/opt/llvm/bin:$PATH cargo clippy --target x86_64-pc-windows-msvc -- -D warnings`
(needs `rustup target add x86_64-pc-windows-msvc` and Homebrew `llvm` for `llvm-rc`).

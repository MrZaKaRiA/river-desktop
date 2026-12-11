# RIVER ERP — Windows & Linux app (Rust)

The desktop app for **Windows and Linux**, written in Rust with
[Tauri 2](https://v2.tauri.app) (a Rust core over the system webview: WebView2
on Windows, WebKitGTK on Linux). macOS, iPhone/iPad and Android keep their own
native apps; this one is not shipped for macOS (it only runs there for
development).

## What it does

- **Your own server.** On first launch it asks for your RIVER address, the
  same page as the phone apps (`public/mobile/index.html`, copied in at build
  time by `build.rs`). It checks that a RIVER server answers there (`/ready`),
  keeps the address (`server.json` in the app's config folder) and from then
  on opens it; your server's own login page does user, password and 2FA.
  HTTPS only. **RIVER › Changer de serveur** forgets it.
- **Unreachable server:** the « Serveur injoignable » page with *Réessayer* /
  *Changer d'adresse*.
- **External links** open in the default browser; mail, phone and WhatsApp
  links go to the system. Pages of your server stay in the app; a PDF or a
  page the app opens with `window.open` gets its own RIVER window.
- **Downloads** (exports, PDFs) go to the Downloads folder, never over an
  existing file (`facture (1).pdf`…), and are shown in the file manager.
- **Printing:** the page's own print buttons, and **RIVER › Imprimer…**
  (Ctrl+P), which prints the current window.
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
  opens that page in the main window. Widgets reopen where you left them.
- Menus in French, English or Arabic (system language).

**No auto-update:** RIVER has no release channel yet (no GitHub releases, no
update server). Once one exists, the Tauri updater plugin can be wired to it.

**Security:** no page gets Tauri commands except the bundled widget page.
The server's pages have no IPC at all, and the connect page talks to the app
with `rivershell://` links, as on Android.

## Icons

`icons/` is the owner's mark (`resources/brand/river-icon.png`, never redrawn)
in black and white, made with the same ImageMagick step as
`scripts/app-icon/render.cjs`. To regenerate:

```bash
apps/desktop-rust/scripts/icons.sh
```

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
sudo apt install libwebkit2gtk-4.1-dev build-essential curl wget file libxdo-dev libssl-dev librsvg2-dev patchelf
cargo install tauri-cli --version '^2' --locked
cd apps/desktop-rust
cargo tauri build --bundles appimage,deb
```

Installers: `target/release/bundle/appimage/*.AppImage` and `target/release/bundle/deb/*.deb`.

## Build without a Windows or Linux machine

`.github/workflows/desktop-rust-build.yml` builds both on GitHub's runners.
It is **manual only**: Actions → « Desktop app — Windows & Linux (Rust) » →
Run workflow. The installers are in the run's artifacts. The builds are
unsigned. To sign, add the certificate as a repository secret and wire it in
the workflow; never commit it.

## Develop

```bash
cd apps/desktop-rust
cargo clippy --all-targets -- -D warnings && cargo test
RIVER_SERVER_URL=http://127.0.0.1:8000 cargo tauri dev   # debug builds only: opens a local server, http allowed
```

From a Mac you can also type-check the Windows target:
`PATH=/opt/homebrew/opt/llvm/bin:$PATH cargo clippy --target x86_64-pc-windows-msvc -- -D warnings`
(needs `rustup target add x86_64-pc-windows-msvc` and Homebrew `llvm` for `llvm-rc`).

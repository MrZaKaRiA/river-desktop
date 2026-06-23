# Developers & operators

Everything for the people who **ship** `river-desktop` — pointing it at an instance,
building it for every platform, signing it so it opens without warnings, and rebranding it.

> End users don't need any of this — they just [download and install](README.md#install).

---

## Connect it to your instance

The app needs one thing: the URL of a running RIVER ERP instance.

**At runtime (default).** Ship the generic build; each user types their instance URL on
first launch and the app remembers it. Nothing to configure.

**Baked in at build time.** Distributing to your own team and want the URL pre-filled?

```bash
npm run set-url -- https://erp.yourcompany.com
```

This writes the default into the launcher; run it again any time to change it. The URL must
start with `http://` or `https://`.

---

## Build all platforms with GitHub Actions

The repo's [`.github/workflows/build.yml`](.github/workflows/build.yml) produces every
installer — macOS (arm64 + x64), Windows (ARM64 + x64), and Linux (ARM64 + x64) — each on a
**native-architecture runner**, so the ARM builds are true ARM64, never cross-compiled.

```bash
# tag a version and push — CI builds and attaches the installers to a draft Release
git tag v0.1.0
git push origin v0.1.0
```

Or run it manually from the **Actions** tab (optionally typing a default URL to bake in).
Each artifact is uploaded under a strict, self-describing name, e.g.
`RIVER-ERP_0.1.0_Windows-ARM64.msi`.

---

## Open without warnings (macOS + Windows)

A freshly **downloaded** app is unsigned, so the OS warns once before it runs. This is an OS
policy for un-notarized / un-signed apps — not a bug. Here's how to make those warnings
disappear for everyone.

### macOS — sign & notarize (the real fix)

The **only** way a downloaded macOS app opens with **zero** prompts for all users is to sign
it with an **Apple Developer ID** and **notarize** it with Apple. That needs an
[Apple Developer Program](https://developer.apple.com/programs/) membership ($99/yr).

**This workflow is already wired for it.** Add these six repository secrets
(*Settings → Secrets and variables → Actions*) and the next build is automatically signed and
notarized — no YAML edits:

| Secret | What it is |
| --- | --- |
| `APPLE_CERTIFICATE` | base64 of your **Developer ID Application** `.p12` (`base64 -i cert.p12 \| pbcopy`) |
| `APPLE_CERTIFICATE_PASSWORD` | the password you set when exporting that `.p12` |
| `APPLE_SIGNING_IDENTITY` | e.g. `Developer ID Application: Your Name (TEAMID)` |
| `APPLE_ID` | your Apple ID email |
| `APPLE_PASSWORD` | an **app-specific password** ([account.apple.com](https://account.apple.com) → Sign-In & Security → App-Specific Passwords) |
| `APPLE_TEAM_ID` | your 10-character Team ID |

With the secrets present, the build signs + notarizes; with them absent, it falls back to an
**ad-hoc signature** (the app still installs, but a downloaded copy shows the one-time prompt,
cleared with `xattr -cr "/Applications/RIVER ERP.app"`). The signing logic lives in the
*"Configure macOS signing"* step of the workflow and only activates the credentials when they
exist — so an unsigned build never fails on an empty identity.

> Get the certificate at <https://developer.apple.com/account/resources/certificates> (create
> a **Developer ID Application** certificate), download it, add it to Keychain, then export as
> `.p12`. The credentials live only in GitHub's encrypted secrets — never in the repo.

### Windows — code signing

Windows SmartScreen shows *"Windows protected your PC"* for unsigned installers. Removing it
needs an **Authenticode code-signing certificate** (from a CA such as DigiCert, Sectigo, etc.).
Add it as a secret and a signing step to the Windows job; until then, users click
**More info → Run anyway** once.

---

## Build locally (one OS at a time)

Prerequisites: a recent **Node.js**, the **Rust** toolchain, and the
[Tauri v2 system prerequisites](https://v2.tauri.app/start/prerequisites/) for your OS.

```bash
npm install                                   # dependencies
npm run icons                                 # regenerate the icon set from app-icon.png
npm run set-url -- https://erp.yourco.com     # optional: bake a default URL
npm run dev                                   # run the launcher live
npm run build                                 # installers for THIS OS → src-tauri/target/release/bundle/
```

Apps you build locally are **not quarantined**, so they open with no Gatekeeper/SmartScreen
prompt — handy for testing.

---

## Make it yours (white-label)

`river-desktop` is a thin, themeable shell.

| What | Where |
| --- | --- |
| Default instance URL | `npm run set-url -- <url>` (omit for the runtime prompt) |
| App name & identifier | `src-tauri/tauri.conf.json` — `productName`, `identifier`, window title |
| App icon | replace `app-icon.png` (1024×1024) and run `npm run icons` — or edit `assets/icon.svg` |
| Window defaults | `app.windows[0]` in `src-tauri/tauri.conf.json` |
| Login-field matching | the selector list in `build_prefill_script()` in `src-tauri/src/lib.rs` |
| Brand art & colours | `assets/*.svg`, `src/style.css` — monochrome zinc (`#18181B` on `#FAFAFA`) |

---

## Layout

```
river-desktop/
├─ assets/                  # branding & marketing art (SVG)
│  ├─ icon.svg · banner.svg · features.svg · how-it-works.svg
├─ app-icon.png             # 1024×1024 source for every platform icon
├─ src/                     # launcher UI (vanilla HTML/JS — no build step)
│  ├─ index.html · app.js · style.css
├─ src-tauri/               # the Tauri (Rust) app
│  ├─ src/lib.rs            # open_site command + first-party logo fetch + prefill
│  ├─ tauri.conf.json       # windows, bundle targets, identifier
│  └─ capabilities/default.json   # IPC scoped to the launcher window only
├─ scripts/                 # set-default-url + placeholder-icon generators
├─ .github/workflows/build.yml    # native cross-CPU build → strictly-named draft release
└─ package.json
```

---

## Security model

- The window that loads your RIVER instance has **no IPC bridge** — native commands are
  scoped to the local launcher window only (`src-tauri/capabilities/default.json`).
- The instance URL is validated (`http`/`https` only) before any window opens.
- The launcher's logo lookup contacts **only your instance** — never a third-party aggregator.
- Pre-filled credentials are stored in local storage **on the user's machine**, only on opt-in.
  For a hardened build, move them to the OS keychain via `tauri-plugin-stronghold` / `keyring`.
- **2FA is never stored or auto-entered.**

---

## Brand

Monochrome, always. Dark zinc `#18181B` / `#141414` / `#09090B`, near-white `#FAFAFA` /
`#FFFFFF`, muted greys `#71717A` / `#A1A1AA` / `#E4E4E7`. No orange, no other hue. The wordmark
is **RIVER ERP** (or **RIVER**); the mark is a dark rounded square holding the white **RIVER**
wordmark above a subtle river wave.

MIT © 2026 MrZaKaRiA. See [`LICENSE`](LICENSE).

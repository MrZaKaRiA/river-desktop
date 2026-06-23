<p align="center">
  <img src="assets/banner.svg" alt="RIVER ERP — the all-in-one business OS, on your desktop" width="100%">
</p>

<p align="center">
  <img alt="macOS" src="https://img.shields.io/badge/macOS-Apple%20Silicon%20%2B%20Intel-18181B?style=flat-square&logo=apple&logoColor=FAFAFA">
  <img alt="Windows" src="https://img.shields.io/badge/Windows-ARM64%20%2B%20x64-18181B?style=flat-square&logo=windows&logoColor=FAFAFA">
  <img alt="Linux" src="https://img.shields.io/badge/Linux-deb%20%C2%B7%20AppImage%20%C2%B7%20rpm%20(ARM64%20%2B%20x64)-18181B?style=flat-square&logo=linux&logoColor=FAFAFA">
  <img alt="Built with Tauri v2" src="https://img.shields.io/badge/built%20with-Tauri%20v2-18181B?style=flat-square&logo=tauri&logoColor=FAFAFA">
  <img alt="Size ~5 MB" src="https://img.shields.io/badge/size-~5%20MB-18181B?style=flat-square">
  <img alt="License MIT" src="https://img.shields.io/badge/license-MIT-18181B?style=flat-square">
</p>

<h1 align="center">Run your entire company from one native window.</h1>

<p align="center">
  <strong>RIVER ERP</strong> is the all-in-one, self-hosted business OS for Morocco &amp; the EU.<br>
  <code>river-desktop</code> is its native launcher — point it at your instance and RIVER opens in a focused desktop app.
</p>

<p align="center">
  <a href="../../releases"><strong>Download</strong></a>
  &nbsp;·&nbsp;
  <a href="#how-the-desktop-app-works"><strong>How it works</strong></a>
  &nbsp;·&nbsp;
  <a href="#for-operators--developers"><strong>Build &amp; rebrand</strong></a>
</p>

---

## Meet RIVER

There was never one place to run a business. You stitched together a CRM, a billing tool, a point of sale, a payroll service, a spreadsheet for cash-flow, another for inventory — a dozen subscriptions that don't talk to each other, each holding a different slice of your company hostage in someone else's cloud.

**RIVER ERP is the system that should have existed all along.** One platform where a sale flows into an invoice, the invoice into your treasury, the treasury into your reports, and the report straight to the Moroccan tax authority — without a single export, re-key, or integration glued on after the fact.

It is **self-hosted**: your data lives on your server, not behind a per-seat meter you don't control. It is **privacy-first** by design — even vendor logos are served without leaking your suppliers to third-party aggregators. It is **localized** for the way real companies operate here — full **French, English, and Arabic with right-to-left** throughout. And it ships **built-in DGI e-invoicing** for Morocco, a genuine differentiator most global ERPs simply don't have.

> One platform instead of QuickBooks + a POS + a CRM + a payroll tool + five spreadsheets.
> Self-hosted instead of rented. Private by design instead of by promise.

This isn't a roadmap. Every module below is shipping today. RIVER is the quiet confidence of opening one app in the morning and knowing the whole business is in there.

---

## What's inside

<p align="center">
  <img src="assets/features.svg" alt="RIVER ERP module map — one platform, every department" width="100%">
</p>

### Sell, bill, and get paid
- **Core ERP + CRM** for clients and prospects in one ledger
- **Sales documents** — proposals, quotes (*devis*), and invoices (*factures*)
- **Subscriptions** — SaaS-style recurring billing for your own customers
- **Payments** — an online pay page supporting **Stripe, CMI, PayPal**, and manual methods
- **Point of Sale** — full **Commerce** (supermarket) *and* **Restaurant**: floor plan, reservations, online ordering, loyalty, gift cards, tips, price rules, and restaurant analytics

### Run the money and the back office
- **Finance &amp; treasury** — cash-flow forecast, dunning &amp; reminders (*relances*), banks, credits &amp; debts, cheques, and due dates
- **Multi-currency** — amounts converted to a base currency, so mixed-currency totals are always honest
- **Purchases** — supplier orders, supplier invoices, and suppliers
- **Inventory &amp; product catalogue**, plus **Production &amp; bills of materials (BOM)** and **Logistics &amp; shipping**
- **Expenses** — including recurring expenses with tags &amp; categories, budgets, and price history
- **Reports &amp; accounting** with accounting regularization
- **Payroll &amp; HR** with contracts
- **DGI compliance (Morocco)** — built-in e-invoicing submission to the Moroccan tax authority

### Plan, build, and scale
- **Tasks &amp; planning** with a personal *"My day"* workspace
- **AI workspace + AI archives**
- **Cap table &amp; investor portal** — with its own dedicated investor login
- **Integrations &amp; developer** — 25 third-party services wired, plus APIs &amp; webhooks
- **Multi-company**, **document templates**, and **custom fields**
- An **arrangeable dashboard** and **Owner OS** built on a clean **shadcn-vue** design system

> Instead of assembling a CRM + a POS + a payroll tool + an accounting suite and praying they reconcile, you run one platform — that you own.

---

## Your business, on every device

RIVER is a **Laravel + Vue 3 + Tailwind v4** single-page app, backed by **SQLite or MariaDB**, fully **self-hostable**, and installable as a **PWA** with native mobile chrome. It's fast everywhere.

`river-desktop` makes it feel like it was *born* on your Mac, your PC, and your Linux box. It's a **true native launcher built with Tauri v2** — Rust plus your operating system's own webview. That means a download around **~5 MB**, not the hundreds of megabytes of a bundled Electron browser. No Chromium shipped in the box. No background battery drain from a second browser engine. Just your ERP, in a clean window, where it belongs.

And every build is **native to its CPU**. Apple Silicon, Windows on ARM, and ARM Linux are compiled on real ARM64 runners — **not x64 running under translation** — so they're light, cool, and instant from the first launch.

|  | `river-desktop` | A browser tab | A bundled-browser app |
| --- | --- | --- | --- |
| **Runtime** | Your OS's own webview | Your whole browser | A second browser engine in the box |
| **Footprint** | A fraction of the size (~5 MB) | — | Heavyweight |
| **Talks to** | **Only your instance** | Anything you navigate to | Whatever it ships with |
| **Window** | A dedicated, distraction-free app | One tab among many | A wrapped web page |

---

<h2 id="how-the-desktop-app-works">How the desktop app works</h2>

<p align="center">
  <img src="assets/how-it-works.svg" alt="Three steps: enter your instance URL, sign in securely, work natively" width="100%">
</p>

1. **Enter your URL.** The first time you launch, you tell `river-desktop` where your RIVER instance lives — for example `https://erp.yourco.ma`. It remembers it, and shows your instance's own brand logo as you type.
2. **Sign in securely.** RIVER loads in the native window and you authenticate with **email + password + 2FA**, exactly as you would in a browser.
3. **Work natively.** A focused, distraction-free desktop window — no tabs, no address bar, no clutter. Just RIVER.

> 🔒 **Your 2FA code is never stored — and never auto-filled.** The launcher is a window onto *your* server. It only ever contacts your instance, holds no copy of your business data, and the second factor is always entered by hand, against your RIVER instance, every time.

---

## Get the apps

Grab the native build for your machine from the [**Releases**](../../releases) page. Every file is produced from this repository by the workflow in [`.github/workflows/build.yml`](.github/workflows/build.yml).

| Platform | Architecture | File |
| --- | --- | --- |
| **macOS** | Apple Silicon (M-series) | `RIVER-ERP_0.1.0_macOS-Apple-Silicon-arm64.dmg` |
| **macOS** | Intel | `RIVER-ERP_0.1.0_macOS-Intel-x64.dmg` |
| **Windows** | ARM64 | `RIVER-ERP_0.1.0_Windows-ARM64.msi` *(also `-setup.exe`)* |
| **Windows** | x64 | `RIVER-ERP_0.1.0_Windows-x64.msi` *(also `-setup.exe`)* |
| **Linux** | ARM64 | `RIVER-ERP_0.1.0_Linux-ARM64.deb` *(also `.AppImage`, `.rpm`)* |
| **Linux** | x64 | `RIVER-ERP_0.1.0_Linux-x64.deb` *(also `.AppImage`, `.rpm`)* |

> **First launch on macOS.** A freshly downloaded build is unsigned, so Gatekeeper asks once before it opens. Approve it in **System Settings → Privacy &amp; Security → Open Anyway** — one click, once per version. Windows shows a similar SmartScreen prompt (*More info → Run anyway*). See [`SIGNING.md`](SIGNING.md) to notarize/code-sign for warning-free downloads.

---

<p align="center">
  <strong>One platform. Your data. Every department.</strong><br>
  Stop renting a dozen tools. Run your whole company from one native window.<br><br>
  <a href="../../releases"><strong>⬇  Download RIVER for desktop →</strong></a>
</p>

---

<br>

# For operators &amp; developers

The rest of this README is for the people who ship `river-desktop`: pointing it at an instance, building it for every platform, rebranding it, and understanding its security model.

## Connect it to your instance

The desktop app needs one thing: the URL of a running RIVER ERP instance. There are two ways to provide it.

**At runtime (per user).** Leave the build generic and let each user type their instance URL on first launch. This is the default — the launcher prompts once and remembers it.

**Baked in at build time (for a fixed deployment).** If you're distributing RIVER to your own team and want the URL pre-filled, bake it before you build:

```bash
npm run set-url -- https://erp.yourco.ma
```

This writes your instance URL into the launcher's default so every build opens straight to your server. Run it again any time to change the target; ship the runtime prompt by simply not running it. The URL must start with `http://` or `https://`.

## Build all platforms with GitHub Actions

The repo includes a release workflow that produces every artifact in the download table above — macOS (arm64 + x64), Windows (ARM64 + x64), and Linux (ARM64 + x64) — and attaches them to a GitHub Release. Each target builds on a **native-architecture runner**, so the ARM binaries are true ARM64 builds, never cross-compiled.

```bash
# tag a version and push — CI builds and attaches the installers to a draft Release
git tag v0.1.0
git push origin v0.1.0
```

You can also run it manually from the **Actions** tab and optionally type a default URL to bake in. Either way the workflow fans out across native runners, packages each target, and uploads the assets under the strict file names listed above. No local cross-compilation required.

## Build locally

Prerequisites: a recent **Node.js**, the **Rust** toolchain, and the [Tauri v2 system prerequisites](https://v2.tauri.app/start/prerequisites/) for your OS.

```bash
# install dependencies
npm install

# run the launcher in development
npm run dev

# produce a native build for the current machine
npm run build
```

Output bundles land in `src-tauri/target/release/bundle/`. Apps you build locally are not quarantined, so they open without the Gatekeeper/SmartScreen prompt.

## Make it yours

`river-desktop` is a thin, themeable shell. The defaults below are the RIVER brand — change them for a white-label deployment.

| What | Where | Notes |
| --- | --- | --- |
| Default instance URL | `npm run set-url -- <url>` | Bakes a fixed target; omit for the runtime prompt |
| App name &amp; identifier | `src-tauri/tauri.conf.json` | `productName`, `identifier`, window title |
| Icon | `assets/icon.svg` → `app-icon.png` → `npm run icons` | Regenerates every platform icon from the master art |
| Window defaults | `src-tauri/tauri.conf.json` | Launcher size, min-size, title, centering |
| Brand colours | `assets/*.svg`, `src/style.css` | Monochrome zinc — see brand rules below |

## Layout

```
river-desktop/
├─ assets/
│  ├─ banner.svg          # README hero
│  ├─ features.svg        # module map
│  ├─ how-it-works.svg    # 3-step diagram
│  └─ icon.svg            # master brand mark (export → app-icon.png)
├─ src/                   # launcher front-end (URL entry, logo, loader)
│  ├─ index.html
│  ├─ app.js              # config screen + privacy-first logo fetch
│  └─ style.css
├─ src-tauri/
│  ├─ src/lib.rs          # Rust entry — opens the instance in a native window
│  ├─ capabilities/       # IPC scope: launcher window only
│  ├─ icons/              # generated platform icons
│  └─ tauri.conf.json     # app config: name, window, bundle targets
├─ scripts/
│  ├─ set-default-url.mjs # `npm run set-url` — bake instance URL
│  └─ make-placeholder-icon.mjs
├─ .github/workflows/
│  └─ build.yml           # multi-platform release build
├─ SIGNING.md             # macOS notarization / Windows code-signing
├─ LICENSE
└─ package.json
```

## Security notes

Built to be boring on purpose — the less the launcher can do, the less there is to trust.

- **The remote window has no IPC bridge.** Native commands are scoped to the local launcher window only (`src-tauri/capabilities/`); the window that loads your RIVER instance is intentionally left out, so the loaded web app has no access to Tauri commands or the host.
- **The instance URL is validated.** Both the launcher and the Rust side accept only `http`/`https` URLs before opening them — the shell can't be pointed at arbitrary local schemes.
- **It only ever talks to your instance.** Even the brand logo in the launcher header is fetched from *your* server's own public settings and icons — never a third-party logo aggregator, mirroring the RIVER web app's privacy stance.
- **Credentials are local-only and opt-in.** Anything the launcher remembers stays on your machine; a password is only saved when you tick *Remember*, and nothing is sent anywhere except your own instance.
- **2FA is never stored or auto-filled.** The second factor is entered by hand against your RIVER instance at sign-in, and is never persisted by the desktop app.

---

## Brand

Monochrome, always. Dark zinc `#18181B` / `#141414` / `#09090B`, near-white `#FAFAFA` / `#FFFFFF`, muted greys `#71717A` / `#A1A1AA` / `#E4E4E7`. No orange, no other hue. The wordmark is **RIVER ERP** (or **RIVER**); the mark is a dark rounded square holding the white **RIVER** wordmark above a subtle white river wave. Clean, premium, high-contrast, lots of negative space.

## License

MIT © 2026 RIVER ERP. See [`LICENSE`](LICENSE).

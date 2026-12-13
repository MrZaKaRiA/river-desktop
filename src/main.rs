//! RIVER ERP for the desktop (Windows, Linux; macOS for development).
//!
//! One window on the user's own RIVER server. The first launch shows the
//! phone apps' connect page (web/index.html, bundled as is): the
//! person types the address, the shell checks that a RIVER server answers
//! there (`/ready`) and keeps it; from then on the window opens that server
//! and its own login page does the user, password and 2FA.
//!
//! The connect page talks to the shell with `rivershell://` links, exactly as
//! on Android (RiverShellPlugin.shellLink): `connect?url=`, `retry`,
//! `change-server`, plus `open?url=` for an external link. The server's pages
//! get the phone apps' bridge (bridge.rs: one command, `river_shell`, allowed
//! to the chosen server only; on macOS also moving the window by its top bar).
//! `rivererp://open?path=…`, `rivererp://palette` and `rivererp://change-server`
//! work as on iOS.
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod bridge;
mod server;
mod widgets;

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;

use tauri::menu::{Menu, MenuItem, PredefinedMenuItem, Submenu};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri_plugin_deep_link::DeepLinkExt;
use tauri::webview::{DownloadEvent, NewWindowResponse, PageLoadEvent};
use tauri::{AppHandle, Manager, Url, WebviewUrl, WebviewWindow, WebviewWindowBuilder, Wry};
use tauri_plugin_opener::OpenerExt;

pub const MAIN: &str = "main";

/// External links leave for the default browser. A link to another site is
/// caught where it is clicked (a navigation handler also sees the iframes on
/// Linux and macOS, where a payment or map frame must still load).
const LINK_SCRIPT: &str = r#"(function () {
  if (!/^https?:$/.test(location.protocol) || location.hostname === 'tauri.localhost') return;
  document.addEventListener('click', function (e) {
    if (e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    var a = e.target && e.target.closest ? e.target.closest('a[href]') : null;
    if (!a || a.hasAttribute('download')) return;
    var u;
    try { u = new URL(a.href, location.href); } catch (_) { return; }
    if ((u.protocol === 'http:' || u.protocol === 'https:') && u.origin !== location.origin) {
      e.preventDefault();
      location.href = 'rivershell://open?url=' + encodeURIComponent(u.href);
    }
  });
})();"#;

/// macOS only: the window has no title bar (TitleBarStyle::Overlay, below), so
/// the page's own top bar is the strip it is dragged by and clears the window's
/// three buttons. `river-desktop-mac` on <html> is what the web app's CSS reads
/// (padding for the buttons); a mousedown on the bar's empty area starts the
/// native drag, a double click zooms, as a title bar would. The two commands
/// are allowed to this server's origin only (bridge::allow_server).
#[cfg(target_os = "macos")]
const MAC_SCRIPT: &str = r#"(function () {
  var mark = function () { document.documentElement.classList.add('river-desktop-mac'); };
  if (document.documentElement) mark(); else document.addEventListener('DOMContentLoaded', mark);
  var BAR = '.topbar';
  var LIVE = 'a,button,input,select,textarea,label,summary,[role=button],[role=menuitem],[role=link],[contenteditable],[tabindex]:not([tabindex="-1"])';
  document.addEventListener('mousedown', function (e) {
    if (e.button !== 0 || !e.target || !e.target.closest) return;
    var bar = e.target.closest(BAR);
    if (!bar || e.target.closest(LIVE)) return;
    var w = window.__TAURI__ && window.__TAURI__.window && window.__TAURI__.window.getCurrentWindow();
    if (!w) return;
    e.preventDefault();
    if (e.detail === 2) w.toggleMaximize(); else w.startDragging();
  }, true);
})();"#;

/// Schemes a link may hand to the system (mail, phone, WhatsApp…).
const SYSTEM_SCHEMES: &[&str] = &["mailto", "tel", "sms", "callto", "whatsapp", "skype", "msteams"];

pub struct Shell {
    /// The RIVER server the window is on (None: the connect page).
    origin: Mutex<Option<Url>>,
    /// Where server.json lives.
    pub config_dir: PathBuf,
    popups: AtomicUsize,
    /// Origins given the bridge this run (bridge::allow_server).
    pub allowed: Mutex<std::collections::HashSet<String>>,
}

impl Shell {
    pub fn origin(&self) -> Option<Url> {
        self.origin.lock().ok().and_then(|o| o.clone())
    }
    pub fn next_popup(&self) -> usize {
        self.popups.fetch_add(1, Ordering::Relaxed)
    }
    fn set_origin(&self, origin: Option<Url>) {
        if let Ok(mut o) = self.origin.lock() {
            *o = origin;
        }
    }
}

// ------------------------------------------------------------------ words

#[derive(Clone, Copy)]
enum Lang {
    Fr,
    En,
    Ar,
}

fn lang() -> Lang {
    match sys_locale::get_locale().unwrap_or_default().get(..2).unwrap_or("") {
        "en" => Lang::En,
        "ar" => Lang::Ar,
        _ => Lang::Fr,
    }
}

pub fn word(key: &str) -> &'static str {
    match (lang(), key) {
        (Lang::Fr, "change") => "Changer de serveur",
        (Lang::En, "change") => "Change server",
        (Lang::Ar, "change") => "تغيير الخادم",
        (Lang::Fr, "reload") => "Recharger",
        (Lang::En, "reload") => "Reload",
        (Lang::Ar, "reload") => "إعادة التحميل",
        (Lang::Fr, "print") => "Imprimer…",
        (Lang::En, "print") => "Print…",
        (Lang::Ar, "print") => "طباعة…",
        (Lang::Fr, "downloads") => "Ouvrir le dossier Téléchargements",
        (Lang::En, "downloads") => "Open the Downloads folder",
        (Lang::Ar, "downloads") => "فتح مجلد التنزيلات",
        (Lang::Fr, "edit") => "Édition",
        (Lang::En, "edit") => "Edit",
        (Lang::Ar, "edit") => "تحرير",
        (Lang::Fr, "view") => "Affichage",
        (Lang::En, "view") => "View",
        (Lang::Ar, "view") => "عرض",
        (Lang::Fr, "widgets") => "Widgets",
        (Lang::En, "widgets") => "Widgets",
        (Lang::Ar, "widgets") => "الأدوات",
        (Lang::Fr, "add_widget") => "Nouveau widget sur le bureau",
        (Lang::En, "add_widget") => "New desktop widget",
        (Lang::Ar, "add_widget") => "أداة جديدة على سطح المكتب",
        (Lang::Fr, "show_widgets") => "Afficher les widgets",
        (Lang::En, "show_widgets") => "Show the widgets",
        (Lang::Ar, "show_widgets") => "إظهار الأدوات",
        (Lang::Fr, "file") => "Fichier",
        (Lang::En, "file") => "File",
        (Lang::Ar, "file") => "ملف",
        (Lang::Fr, "new") => "Nouveau",
        (Lang::En, "new") => "New",
        (Lang::Ar, "new") => "جديد",
        (Lang::Fr, "new_empty") => "Vos actions rapides apparaîtront ici",
        (Lang::En, "new_empty") => "Your Quick actions will appear here",
        (Lang::Ar, "new_empty") => "ستظهر إجراءاتك السريعة هنا",
        (Lang::Fr, "search") => "Rechercher dans RIVER…",
        (Lang::En, "search") => "Search RIVER…",
        (Lang::Ar, "search") => "البحث في RIVER…",
        (Lang::Fr, "back") => "Précédent",
        (Lang::En, "back") => "Back",
        (Lang::Ar, "back") => "رجوع",
        (Lang::Fr, "forward") => "Suivant",
        (Lang::En, "forward") => "Forward",
        (Lang::Ar, "forward") => "تقدّم",
        (Lang::Fr, "open") => "Ouvrir RIVER",
        (Lang::En, "open") => "Open RIVER",
        (Lang::Ar, "open") => "فتح RIVER",
        (Lang::Fr, "quit") => "Quitter RIVER",
        (Lang::En, "quit") => "Quit RIVER",
        (Lang::Ar, "quit") => "إنهاء RIVER",
        (Lang::Fr, "quick_actions") => "Actions rapides",
        (Lang::En, "quick_actions") => "Quick actions",
        (Lang::Ar, "quick_actions") => "إجراءات سريعة",
        (Lang::Fr, "quick_actions_desc") => "Vos raccourcis RIVER, comme sur le téléphone.",
        (Lang::En, "quick_actions_desc") => "Your RIVER shortcuts, as on the phone.",
        (Lang::Ar, "quick_actions_desc") => "اختصاراتك في RIVER، كما على الهاتف.",
        // The connect page's hint names the phone's long-press; here it is the menu.
        (Lang::Fr, "hint") => "Pour changer d'adresse plus tard : menu RIVER › Changer de serveur.",
        (Lang::En, "hint") => "To change the address later: RIVER menu › Change server.",
        (Lang::Ar, "hint") => "لتغيير العنوان لاحقًا: قائمة RIVER › تغيير الخادم.",
        _ => "",
    }
}

// -------------------------------------------------------------- addresses

/// The bundled connect page, as the webview addresses it.
fn local_page(query: &str) -> Url {
    let base = if cfg!(windows) { "http://tauri.localhost/index.html" } else { "tauri://localhost/index.html" };
    let mut u = Url::parse(base).expect("static url");
    if !query.is_empty() {
        u.set_query(Some(query));
    }
    u
}

fn is_local(url: &Url) -> bool {
    url.scheme() == "tauri" || url.host_str() == Some("tauri.localhost")
}

fn unreachable_page(origin: &Url) -> Url {
    let shown = origin.as_str().trim_end_matches('/');
    let query: String = url::form_urlencoded::Serializer::new(String::new())
        .append_pair("state", "unreachable")
        .append_pair("url", shown)
        .finish();
    local_page(&query)
}

/// `RIVER_SERVER_URL` opens a server without the question — debug builds only.
fn dev_override() -> Option<Url> {
    if !cfg!(debug_assertions) {
        return None;
    }
    std::env::var("RIVER_SERVER_URL").ok().and_then(|v| server::normalise(&v))
}

fn main_window(app: &AppHandle) -> Option<WebviewWindow> {
    app.get_webview_window(MAIN)
}

fn go(app: &AppHandle, url: Url) {
    if let Some(w) = main_window(app) {
        let _ = w.navigate(url);
    }
}

pub fn open_outside(app: &AppHandle, url: &str) {
    if let Err(e) = app.opener().open_url(url, None::<&str>) {
        eprintln!("[river] could not open {url}: {e}");
    }
}

/// Open the server, or say it cannot be reached (Réessayer / Changer d'adresse).
fn open_server(app: &AppHandle, origin: Url) {
    let app = app.clone();
    std::thread::spawn(move || {
        if server::looks_like_river(&origin) {
            go(&app, origin);
        } else {
            go(&app, unreachable_page(&origin));
        }
    });
}

// -------------------------------------------------------- rivershell links

fn shell_link(app: &AppHandle, url: &Url) {
    let shell = app.state::<Shell>();
    let param = |name: &str| url.query_pairs().find(|(k, _)| k == name).map(|(_, v)| v.into_owned());
    match url.host_str().unwrap_or("") {
        "connect" => {
            let typed = param("url").unwrap_or_default();
            if server::candidates(&typed).is_empty() {
                connect_failed(app, "invalid");
                return;
            }
            let app = app.clone();
            std::thread::spawn(move || {
                // The origin RIVER finally answers at (http://x → https://x).
                let found = server::check(&typed);
                if let server::Check::River(origin) = found {
                    let shell = app.state::<Shell>();
                    if let Err(e) = server::save(&shell.config_dir, &origin) {
                        eprintln!("[river] could not keep the address: {e}");
                    }
                    shell.set_origin(Some(origin.clone()));
                    bridge::allow_server(&app, &origin);
                    go(&app, origin);
                } else {
                    connect_failed(&app, found.reason());
                }
            });
        }
        "retry" => match shell.origin() {
            Some(origin) => open_server(app, origin),
            None => go(app, local_page("")),
        },
        "change-server" => change_server(app),
        "open" => {
            if let Some(target) = param("url").and_then(|v| Url::parse(&v).ok()) {
                if matches!(target.scheme(), "http" | "https") {
                    open_outside(app, target.as_str());
                }
            }
        }
        _ => {}
    }
}

fn connect_failed(app: &AppHandle, reason: &'static str) {
    if let Some(w) = main_window(app) {
        let _ = w.eval(format!("window.riverConnectFailed && window.riverConnectFailed('{reason}')"));
    }
}

pub fn change_server(app: &AppHandle) {
    let shell = app.state::<Shell>();
    server::clear(&shell.config_dir);
    shell.set_origin(None);
    app.state::<widgets::Widgets>().forget_snapshots(&shell.config_dir);
    bridge::forget(app);
    refresh_menu(app);
    go(app, local_page(""));
}

/// `rivererp://open?path=/treasury`, `rivererp://palette`, `rivererp://change-server`
/// (the iOS app's links, RiverLink.swift).
fn river_link(app: &AppHandle, url: &Url) {
    if url.scheme() != "rivererp" {
        return;
    }
    match url.host_str().unwrap_or("") {
        "open" => {
            let path = url.query_pairs().find(|(k, _)| k == "path").map(|(_, v)| v.into_owned()).unwrap_or_else(|| "/".into());
            bridge::launch(app, &path);
        }
        "palette" => bridge::launch(app, "river:palette"),
        "change-server" => change_server(app),
        _ => {}
    }
}

/// Every navigation of a RIVER window. `false` cancels it.
fn allow_navigation(app: &AppHandle, url: &Url) -> bool {
    match url.scheme() {
        "rivershell" => {
            let (app, url) = (app.clone(), url.clone());
            // Not from inside the webview's own callback.
            std::thread::spawn(move || shell_link(&app, &url));
            false
        }
        "http" | "https" | "tauri" | "about" | "blob" | "data" => true,
        s if SYSTEM_SCHEMES.contains(&s) => {
            open_outside(app, url.as_str());
            false
        }
        _ => false,
    }
}

// --------------------------------------------------------------- windows

/// `window.open`: a page of the server, a PDF (blob:) or an empty tab the page
/// fills (printPdf's popup) opens in a RIVER window; any other site in the
/// browser.
fn new_window(app: &AppHandle, url: Url, features: tauri::webview::NewWindowFeatures) -> NewWindowResponse<Wry> {
    let ours = match url.scheme() {
        "blob" | "about" | "data" => true,
        "http" | "https" => app.state::<Shell>().origin().is_some_and(|o| server::same_origin(&o, &url)),
        _ => false,
    };
    if !ours {
        if matches!(url.scheme(), "http" | "https") || SYSTEM_SCHEMES.contains(&url.scheme()) {
            open_outside(app, url.as_str());
        }
        return NewWindowResponse::Deny;
    }
    let n = app.state::<Shell>().next_popup();
    let builder = river_webview(app, &format!("popup-{n}"), WebviewUrl::External("about:blank".parse().expect("static url")))
        .window_features(features)
        .title("RIVER ERP")
        .on_document_title_changed(|w, title| {
            let _ = w.set_title(&title);
        });
    match builder.build() {
        Ok(window) => NewWindowResponse::Create { window },
        Err(e) => {
            eprintln!("[river] could not open a window: {e}");
            NewWindowResponse::Deny
        }
    }
}

/// A file the page saves (exports, PDFs): into Downloads, never over another
/// file, then shown in the file manager (a webview has no download bar).
fn download(app: &AppHandle, event: DownloadEvent<'_>) -> bool {
    match event {
        DownloadEvent::Requested { destination, .. } => {
            let name = destination
                .file_name()
                .map(|n| n.to_string_lossy().into_owned())
                .filter(|n| !n.is_empty())
                .unwrap_or_else(|| "document".into());
            let dir = app.path().download_dir().unwrap_or_else(|_| std::env::temp_dir());
            *destination = free_name(&dir, &name);
            true
        }
        DownloadEvent::Finished { path: Some(path), success: true, .. } => {
            let _ = app.opener().reveal_item_in_dir(&path);
            true
        }
        _ => true,
    }
}

/// `facture.pdf`, else `facture (1).pdf`, `facture (2).pdf`…
pub fn free_name(dir: &Path, name: &str) -> PathBuf {
    // A name from the server: no folders in it.
    let name = Path::new(name).file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_else(|| "document".into());
    let first = dir.join(&name);
    if !first.exists() {
        return first;
    }
    let p = Path::new(&name);
    let stem = p.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
    let ext = p.extension().map(|e| format!(".{}", e.to_string_lossy())).unwrap_or_default();
    (1..)
        .map(|i| dir.join(format!("{stem} ({i}){ext}")))
        .find(|c| !c.exists())
        .expect("an unused name")
}

fn river_webview<'a>(app: &'a AppHandle, label: &str, url: WebviewUrl) -> WebviewWindowBuilder<'a, Wry, AppHandle> {
    let (nav, win, dl) = (app.clone(), app.clone(), app.clone());
    let builder = WebviewWindowBuilder::new(app, label, url).initialization_script(LINK_SCRIPT).initialization_script(bridge::SCRIPT);
    #[cfg(target_os = "macos")]
    let builder = builder.initialization_script(MAC_SCRIPT);
    builder
        .on_navigation(move |url| allow_navigation(&nav, url))
        .on_new_window(move |url, features| new_window(&win, url, features))
        .on_download(move |_, event| download(&dl, event))
}

fn build_main(app: &AppHandle) -> tauri::Result<WebviewWindow> {
    let shell = app.state::<Shell>();
    let start = match shell.origin() {
        Some(origin) => WebviewUrl::External(origin),
        None => WebviewUrl::App("index.html".into()),
    };
    if let Some(origin) = shell.origin() {
        bridge::allow_server(app, &origin);
    }
    let window = river_webview(app, MAIN, start)
        .title("RIVER ERP")
        .inner_size(1280.0, 820.0)
        .min_inner_size(900.0, 600.0);
    // macOS: no title bar. The close/minimise/zoom buttons sit over the page's
    // own top bar, which clears them and is dragged instead (MAC_SCRIPT).
    #[cfg(target_os = "macos")]
    let window = window.title_bar_style(tauri::TitleBarStyle::Overlay).hidden_title(true);
    window
        .on_page_load(|w, payload| {
            if payload.event() == PageLoadEvent::Started {
                w.app_handle().state::<bridge::Bridge>().page_started();
                return;
            }
            if !is_local(payload.url()) {
                // Signed in, or back online: the widgets read again.
                let app = w.app_handle();
                for id in app.state::<widgets::Widgets>().ids() {
                    widgets::push(app, id);
                }
            } else {
                let hint = serde_json::to_string(word("hint")).unwrap_or_default();
                let _ = w.eval(format!("(function(){{var h=document.querySelector('.hint');if(h)h.textContent={hint};}})()"));
            }
        })
        .build()
}

// ------------------------------------------------------------------ menu

fn focused(app: &AppHandle) -> Option<WebviewWindow> {
    app.webview_windows().into_values().find(|w| w.is_focused().unwrap_or(false)).or_else(|| main_window(app))
}

/// The menu again (the File › New items follow the person's Quick actions).
pub fn refresh_menu(app: &AppHandle) {
    match menu(app) {
        Ok(m) => {
            let _ = app.set_menu(m);
        }
        Err(e) => eprintln!("[river] menu: {e}"),
    }
}

#[cfg(target_os = "macos")]
const BACK_KEY: &str = "Cmd+[";
#[cfg(target_os = "macos")]
const FORWARD_KEY: &str = "Cmd+]";
#[cfg(not(target_os = "macos"))]
const BACK_KEY: &str = "Alt+Left";
#[cfg(not(target_os = "macos"))]
const FORWARD_KEY: &str = "Alt+Right";

fn menu(app: &AppHandle) -> tauri::Result<Menu<Wry>> {
    let tiles = app.try_state::<bridge::Bridge>().and_then(|b| b.tiles.lock().ok().map(|t| t.clone())).unwrap_or_default();
    let new_menu = Submenu::new(app, word("new"), true)?;
    if tiles.is_empty() {
        new_menu.append(&MenuItem::with_id(app, "qa-none", word("new_empty"), false, None::<&str>)?)?;
    }
    for (i, tile) in tiles.iter().enumerate() {
        let label = tile.get("label").and_then(|v| v.as_str()).unwrap_or("");
        // ⌘N / Ctrl+N: the first tile, as on the iPad.
        let key = if i == 0 { Some("CmdOrCtrl+N") } else { None };
        new_menu.append(&MenuItem::with_id(app, format!("qa-{i}"), label, true, key)?)?;
    }
    let file = Submenu::with_items(
        app,
        word("file"),
        true,
        &[
            &new_menu,
            &MenuItem::with_id(app, "search", word("search"), true, Some("CmdOrCtrl+K"))?,
        ],
    )?;
    let river = Submenu::with_items(
        app,
        "RIVER",
        true,
        &[
            &MenuItem::with_id(app, "print", word("print"), true, Some("CmdOrCtrl+P"))?,
            &MenuItem::with_id(app, "downloads", word("downloads"), true, None::<&str>)?,
            &PredefinedMenuItem::separator(app)?,
            &MenuItem::with_id(app, "change-server", word("change"), true, None::<&str>)?,
            &PredefinedMenuItem::separator(app)?,
            &PredefinedMenuItem::quit(app, None)?,
        ],
    )?;
    // Copy/paste shortcuts need the Edit menu on macOS; elsewhere it is harmless.
    let edit = Submenu::with_items(
        app,
        word("edit"),
        true,
        &[
            &PredefinedMenuItem::undo(app, None)?,
            &PredefinedMenuItem::redo(app, None)?,
            &PredefinedMenuItem::separator(app)?,
            &PredefinedMenuItem::cut(app, None)?,
            &PredefinedMenuItem::copy(app, None)?,
            &PredefinedMenuItem::paste(app, None)?,
            &PredefinedMenuItem::select_all(app, None)?,
        ],
    )?;
    let view = Submenu::with_items(
        app,
        word("view"),
        true,
        &[
            &MenuItem::with_id(app, "back", word("back"), true, Some(BACK_KEY))?,
            &MenuItem::with_id(app, "forward", word("forward"), true, Some(FORWARD_KEY))?,
            &PredefinedMenuItem::separator(app)?,
            &MenuItem::with_id(app, "reload", word("reload"), true, Some("CmdOrCtrl+R"))?,
            &PredefinedMenuItem::fullscreen(app, None)?,
        ],
    )?;
    let widgets = Submenu::with_items(
        app,
        word("widgets"),
        true,
        &[
            &MenuItem::with_id(app, "add-widget", word("add_widget"), true, None::<&str>)?,
            &MenuItem::with_id(app, "show-widgets", word("show_widgets"), true, None::<&str>)?,
        ],
    )?;
    Menu::with_items(app, &[&river, &file, &edit, &view, &widgets])
}

fn on_menu(app: &AppHandle, id: &str) {
    match id {
        "print" => {
            if let Some(w) = focused(app) {
                let _ = w.print();
            }
        }
        "reload" => {
            if let Some(w) = focused(app) {
                let _ = w.reload();
            }
        }
        "downloads" => {
            if let Ok(dir) = app.path().download_dir() {
                let _ = app.opener().open_path(dir.to_string_lossy(), None::<&str>);
            }
        }
        "change-server" => change_server(app),
        "add-widget" => widgets::add(app),
        "show-widgets" => widgets::open_all(app),
        "search" => search(app),
        "back" | "forward" => {
            if let Some(w) = focused(app) {
                let _ = w.eval(if id == "back" { "history.back()" } else { "history.forward()" });
            }
        }
        "open" => show_main(app),
        "quit" => app.exit(0),
        _ => {
            if let Some(i) = id.strip_prefix("qa-").and_then(|n| n.parse::<usize>().ok()) {
                let target = app
                    .state::<bridge::Bridge>()
                    .tiles
                    .lock()
                    .ok()
                    .and_then(|t| t.get(i).and_then(|t| t.get("url")).and_then(|u| u.as_str()).map(str::to_string));
                if let Some(target) = target {
                    bridge::launch(app, &target);
                }
            }
        }
    }
}

/// The page's search palette: through the bridge, or (a server from before
/// it) the page's own ⌘K / Ctrl+K.
fn search(app: &AppHandle) {
    if app.state::<bridge::Bridge>().is_ready() {
        bridge::launch(app, "river:palette");
    } else if let Some(w) = main_window(app) {
        show_main(app);
        let mac = cfg!(target_os = "macos");
        let _ = w.eval(format!("document.dispatchEvent(new KeyboardEvent('keydown',{{key:'k',code:'KeyK',metaKey:{mac},ctrlKey:{},bubbles:true}}))", !mac));
    }
}

fn show_main(app: &AppHandle) {
    if let Some(w) = main_window(app) {
        let _ = w.unminimize();
        let _ = w.show();
        let _ = w.set_focus();
    }
}

/// The tray / menu-bar icon: RIVER, its search, a widget, the server.
fn tray(app: &AppHandle) -> tauri::Result<()> {
    let menu = Menu::with_items(
        app,
        &[
            &MenuItem::with_id(app, "open", word("open"), true, None::<&str>)?,
            &MenuItem::with_id(app, "search", word("search"), true, None::<&str>)?,
            &MenuItem::with_id(app, "add-widget", word("add_widget"), true, None::<&str>)?,
            &PredefinedMenuItem::separator(app)?,
            &MenuItem::with_id(app, "change-server", word("change"), true, None::<&str>)?,
            &MenuItem::with_id(app, "quit", word("quit"), true, None::<&str>)?,
        ],
    )?;
    let mut builder = TrayIconBuilder::with_id("river").tooltip("RIVER ERP").menu(&menu).show_menu_on_left_click(false);
    if let Some(icon) = app.default_window_icon() {
        builder = builder.icon(icon.clone());
    }
    builder
        .on_menu_event(|app, event| on_menu(app, event.id().as_ref()))
        .on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click { button: MouseButton::Left, button_state: MouseButtonState::Up, .. } = event {
                show_main(tray.app_handle());
            }
        })
        .build(app)?;
    Ok(())
}

// ------------------------------------------------------------------ main

fn main() {
    tauri::Builder::default()
        // First: a second launch only brings the open window forward.
        .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| show_main(app)))
        // After single-instance (its deep-link feature hands a second launch's link here).
        .plugin(tauri_plugin_deep_link::init())
        .plugin(tauri_plugin_notification::init())
        // Size and place of the main window and the widgets (PDF windows come and go).
        .plugin(tauri_plugin_window_state::Builder::default().with_filter(|label| label == MAIN || widgets::id_of(label).is_some()).build())
        .plugin(tauri_plugin_opener::init())
        .menu(menu)
        .on_menu_event(|app, event| on_menu(app, event.id().as_ref()))
        .invoke_handler(tauri::generate_handler![
            widgets::widget_cached,
            widgets::widget_state,
            widgets::widget_catalogue,
            widgets::widget_save,
            widgets::widget_pin,
            widgets::widget_close,
            widgets::widget_open,
            bridge::river_shell,
        ])
        .setup(|app| {
            let handle = app.handle().clone();
            let config_dir = handle.path().app_config_dir()?;
            let dev = dev_override();
            let origin = dev.clone().or_else(|| server::load(&config_dir));
            handle.manage(widgets::Widgets::load(&config_dir));
            handle.manage(bridge::Bridge::with_tiles(bridge::load_tiles(&config_dir)));
            handle.manage(Shell {
                origin: Mutex::new(origin.clone()),
                config_dir,
                popups: AtomicUsize::new(0),
                allowed: Mutex::new(Default::default()),
            });
            build_main(&handle)?;
            refresh_menu(&handle);
            if let Err(e) = tray(&handle) {
                eprintln!("[river] no tray icon: {e}");
            }
            // rivererp:// links: the one that started the app, then every later one.
            #[cfg(any(windows, target_os = "linux"))]
            if let Err(e) = handle.deep_link().register_all() {
                eprintln!("[river] rivererp:// not registered: {e}");
            }
            if let Ok(Some(urls)) = handle.deep_link().get_current() {
                for u in urls {
                    river_link(&handle, &u);
                }
            }
            let links = handle.clone();
            handle.deep_link().on_open_url(move |event| {
                for u in event.urls() {
                    river_link(&links, &u);
                }
            });
            widgets::open_all(&handle);
            widgets::start_refresh_loop(&handle);
            // The window opens straight on the server; if it does not answer,
            // the connect page's « unreachable » state replaces it.
            if let Some(origin) = origin {
                let app = handle.clone();
                std::thread::spawn(move || {
                    if !server::looks_like_river(&origin) {
                        go(&app, unreachable_page(&origin));
                    }
                });
            }
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running RIVER ERP");
}

//! RIVER ERP for the desktop (Windows, Linux; macOS for development).
//!
//! One window on the user's own RIVER server. The first launch shows the
//! phone apps' connect page (public/mobile/index.html, bundled as is): the
//! person types the address, the shell checks that a RIVER server answers
//! there (`/ready`) and keeps it; from then on the window opens that server
//! and its own login page does the user, password and 2FA.
//!
//! The connect page talks to the shell with `rivershell://` links, exactly as
//! on Android (RiverShellPlugin.shellLink): `connect?url=`, `retry`,
//! `change-server`, plus `open?url=` for an external link. No page — neither
//! the bundled one nor the server's — gets any Tauri command (but on macOS,
//! where the server's own top bar moves and zooms the window: `allow_window_drag`).
#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

mod server;
mod widgets;

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;

use tauri::menu::{Menu, MenuItem, PredefinedMenuItem, Submenu};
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
/// are allowed to this server's origin only (`allow_window_drag`).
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
    /// Origins the window may be dragged from (macOS; see `allow_window_drag`).
    #[cfg(target_os = "macos")]
    dragging: Mutex<std::collections::HashSet<String>>,
}

impl Shell {
    pub fn origin(&self) -> Option<Url> {
        self.origin.lock().ok().and_then(|o| o.clone())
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

fn word(key: &str) -> &'static str {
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

/// `RIVER_SERVER_URL` opens a server without the question — debug builds only
/// (a developer's own machine, where http://127.0.0.1 is allowed).
fn dev_override() -> Option<Url> {
    if !cfg!(debug_assertions) {
        return None;
    }
    std::env::var("RIVER_SERVER_URL").ok().and_then(|v| server::normalise(&v, true))
}

fn main_window(app: &AppHandle) -> Option<WebviewWindow> {
    app.get_webview_window(MAIN)
}

fn go(app: &AppHandle, url: Url) {
    if let Some(w) = main_window(app) {
        let _ = w.navigate(url);
    }
}

fn open_outside(app: &AppHandle, url: &str) {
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
            let Some(origin) = server::normalise(&typed, dev_override().is_some()) else {
                connect_failed(app, "invalid");
                return;
            };
            let app = app.clone();
            std::thread::spawn(move || {
                if server::looks_like_river(&origin) {
                    let shell = app.state::<Shell>();
                    if let Err(e) = server::save(&shell.config_dir, &origin) {
                        eprintln!("[river] could not keep the address: {e}");
                    }
                    shell.set_origin(Some(origin.clone()));
                    #[cfg(target_os = "macos")]
                    allow_window_drag(&app, &origin);
                    go(&app, origin);
                } else {
                    connect_failed(&app, "not_river");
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

fn change_server(app: &AppHandle) {
    let shell = app.state::<Shell>();
    server::clear(&shell.config_dir);
    shell.set_origin(None);
    app.state::<widgets::Widgets>().forget_snapshots(&shell.config_dir);
    go(app, local_page(""));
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
    let n = app.state::<Shell>().popups.fetch_add(1, Ordering::Relaxed);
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
fn free_name(dir: &Path, name: &str) -> PathBuf {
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

/// The one thing the RIVER server's pages may ask the shell for: to move or
/// zoom the window by its top bar (the macOS window has no title bar). Added
/// at run time because the server address is the person's own. Everything
/// else stays closed.
#[cfg(target_os = "macos")]
fn allow_window_drag(app: &AppHandle, origin: &Url) {
    use tauri::ipc::CapabilityBuilder;
    let shell = app.state::<Shell>();
    let key = origin.origin().ascii_serialization();
    let Ok(mut done) = shell.dragging.lock() else { return };
    if !key.starts_with("http") || done.contains(&key) {
        return;
    }
    let capability = CapabilityBuilder::new(format!("window-drag-{}", done.len()))
        .remote(format!("{key}/*"))
        .window(MAIN)
        .permission("core:window:allow-start-dragging")
        .permission("core:window:allow-toggle-maximize");
    match app.add_capability(capability) {
        Ok(()) => {
            done.insert(key);
        }
        Err(e) => eprintln!("[river] window drag not allowed for {key}: {e}"),
    }
}

fn river_webview<'a>(app: &'a AppHandle, label: &str, url: WebviewUrl) -> WebviewWindowBuilder<'a, Wry, AppHandle> {
    let (nav, win, dl) = (app.clone(), app.clone(), app.clone());
    let builder = WebviewWindowBuilder::new(app, label, url).initialization_script(LINK_SCRIPT);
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
    #[cfg(target_os = "macos")]
    if let Some(origin) = shell.origin() {
        allow_window_drag(app, &origin);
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
            if payload.event() != PageLoadEvent::Finished {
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

fn menu(app: &AppHandle) -> tauri::Result<Menu<Wry>> {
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
    Menu::with_items(app, &[&river, &edit, &view, &widgets])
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
        _ => {}
    }
}

// ------------------------------------------------------------------ main

fn main() {
    tauri::Builder::default()
        // First: a second launch only brings the open window forward.
        .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            if let Some(w) = main_window(app) {
                let _ = w.unminimize();
                let _ = w.show();
                let _ = w.set_focus();
            }
        }))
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
        ])
        .setup(|app| {
            let handle = app.handle().clone();
            let config_dir = handle.path().app_config_dir()?;
            let dev = dev_override();
            let origin = dev.clone().or_else(|| server::load(&config_dir));
            handle.manage(widgets::Widgets::load(&config_dir));
            handle.manage(Shell {
                origin: Mutex::new(origin.clone()),
                config_dir,
                popups: AtomicUsize::new(0),
                #[cfg(target_os = "macos")]
                dragging: Mutex::new(Default::default()),
            });
            build_main(&handle)?;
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

//! The phone apps' native bridge, on the desktop.
//!
//! The web app talks to its Android and iOS shells through a Capacitor-shaped
//! object (`window.Capacitor.nativePromise('RiverShell', method, options)`,
//! resources/js/lib/nativeShell.js). This module gives the RIVER server's
//! pages the same object, platform `desktop`, so the page's one code path
//! works here too: files saved to Downloads, PDFs printed through the system
//! dialog, notifications, the Quick actions tiles for the widgets and the
//! File › New menu, a widget or link that opens a page without a reload.
//!
//! One command, `river_shell`, carries every call. It is allowed to exactly
//! one remote origin: the server the person chose (`allow_server`, added at
//! run time because that address is theirs), and checks the calling page's
//! origin again on every call. The widget commands stay with the bundled
//! widget windows (capabilities/widgets.json, build.rs's app manifest).

use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;

use base64::Engine;
use serde_json::{json, Value};
use tauri::{AppHandle, Manager, Url, WebviewUrl, WebviewWindowBuilder, Wry};
use tauri_plugin_notification::NotificationExt;
use tauri_plugin_opener::OpenerExt;

use crate::{server, Shell, MAIN};

/// Injected into every page of the main window; acts on a server's top frame
/// only. Which server may really call is decided on the Rust side (the
/// capability's origin, then `river_shell` itself), never here.
pub const SCRIPT: &str = r#"(function () {
  if (window.top !== window || !/^https?:$/.test(location.protocol) || location.hostname === 'tauri.localhost') return;
  if (window.Capacitor && window.Capacitor.isNativePlatform) return;
  var invoke = function () { return window.__TAURI__ && window.__TAURI__.core && window.__TAURI__.core.invoke; };
  window.Capacitor = {
    isNativePlatform: function () { return true; },
    getPlatform: function () { return 'desktop'; },
    isPluginAvailable: function (name) { return name === 'RiverShell'; },
    nativePromise: function (plugin, method, options) {
      var call = invoke();
      if (!call) return Promise.reject(new Error('native shell unavailable'));
      return call('river_shell', { plugin: String(plugin), method: String(method), options: options || {} });
    }
  };
})();"#;

/// What the page told us and what waits for it.
#[derive(Default)]
pub struct Bridge {
    /// The page took its launch action: it listens to `river:launch` now.
    ready: AtomicBool,
    /// A widget tap, menu or link that came before the page was ready.
    pending: Mutex<Option<String>>,
    /// The person's Quick actions tiles ({ label, url, icon }), from setWidgetContext.
    pub tiles: Mutex<Vec<Value>>,
}

impl Bridge {
    pub fn with_tiles(tiles: Vec<Value>) -> Self {
        Self { tiles: Mutex::new(tiles), ..Default::default() }
    }
    /// A new page started loading: it must ask again before it is sent anything.
    pub fn page_started(&self) {
        self.ready.store(false, Ordering::SeqCst);
    }
    pub fn is_ready(&self) -> bool {
        self.ready.load(Ordering::SeqCst)
    }
}

const TILES_FILE: &str = "quick-actions.json";

pub fn load_tiles(dir: &Path) -> Vec<Value> {
    std::fs::read_to_string(dir.join(TILES_FILE)).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default()
}

fn save_tiles(dir: &Path, tiles: &[Value]) {
    if std::fs::create_dir_all(dir).is_ok() {
        let _ = std::fs::write(dir.join(TILES_FILE), serde_json::to_string(tiles).unwrap_or_else(|_| "[]".into()));
    }
}

/// Another server: its tiles must not stay.
pub fn forget(app: &AppHandle) {
    let dir = app.state::<Shell>().config_dir.clone();
    if let Ok(mut t) = app.state::<Bridge>().tiles.lock() {
        t.clear();
    }
    let _ = std::fs::remove_file(dir.join(TILES_FILE));
}

// ------------------------------------------------------------- permission

/// The chosen server may call `river_shell` (and, on macOS, move the window
/// by its top bar). Once per origin and run.
pub fn allow_server(app: &AppHandle, origin: &Url) {
    use tauri::ipc::CapabilityBuilder;
    let shell = app.state::<Shell>();
    let key = origin.origin().ascii_serialization();
    let Ok(mut done) = shell.allowed.lock() else { return };
    if !key.starts_with("http") || done.contains(&key) {
        return;
    }
    let capability = CapabilityBuilder::new(format!("server-{}", done.len())).remote(format!("{key}/*")).window(MAIN).window("popup-*").permission("allow-river-shell");
    #[cfg(target_os = "macos")]
    let capability = capability.permission("core:window:allow-start-dragging").permission("core:window:allow-toggle-maximize");
    match app.add_capability(capability) {
        Ok(()) => {
            done.insert(key);
        }
        Err(e) => eprintln!("[river] the server's bridge is not allowed for {key}: {e}"),
    }
}

// ----------------------------------------------------------------- launch

/// A widget tile, a menu item or a rivererp:// link wants the page to show
/// `target` (an app path, or `river:palette`). Without a reload when the page
/// listens; otherwise a path is opened, the palette waits for the page.
pub fn launch(app: &AppHandle, target: &str) {
    let Some(origin) = app.state::<Shell>().origin() else { return };
    let is_path = target.starts_with('/') && !target.starts_with("//");
    if !is_path && target != "river:palette" {
        return;
    }
    let Some(main) = app.get_webview_window(MAIN) else { return };
    let _ = main.unminimize();
    let _ = main.show();
    let _ = main.set_focus();
    let bridge = app.state::<Bridge>();
    if bridge.ready.load(Ordering::SeqCst) {
        let arg = serde_json::to_string(target).unwrap_or_default();
        let _ = main.eval(format!("(function(){{var e=new Event('river:launch');e.url={arg};window.dispatchEvent(e);}})()"));
        return;
    }
    if !is_path {
        if let Ok(mut p) = bridge.pending.lock() {
            *p = Some(target.to_string());
        }
    } else if let Ok(url) = origin.join(target) {
        if server::same_origin(&origin, &url) {
            let _ = main.navigate(url);
        }
    }
}

// ---------------------------------------------------------------- command

fn opt_str(o: &Value, k: &str) -> Option<String> {
    o.get(k).and_then(Value::as_str).map(str::to_string)
}

fn decode(o: &Value) -> Result<Vec<u8>, String> {
    let data = o.get("data").and_then(Value::as_str).ok_or("no data")?;
    base64::engine::general_purpose::STANDARD.decode(data.trim()).map_err(|e| e.to_string())
}

/// Files a saved download may be opened with straight away: documents only,
/// never a program or a script.
fn safe_to_open(path: &Path) -> bool {
    const OK: &[&str] = &["pdf", "png", "jpg", "jpeg", "gif", "webp", "csv", "txt", "xlsx", "xls", "docx", "doc", "odt", "ods", "zip", "xml", "json"];
    path.extension().and_then(|e| e.to_str()).is_some_and(|e| OK.contains(&e.to_ascii_lowercase().as_str()))
}

fn save_to_downloads(app: &AppHandle, filename: &str, bytes: &[u8]) -> Result<std::path::PathBuf, String> {
    let dir = app.path().download_dir().unwrap_or_else(|_| std::env::temp_dir());
    let path = crate::free_name(&dir, filename);
    std::fs::write(&path, bytes).map_err(|e| e.to_string())?;
    Ok(path)
}

/// A PDF through the system print dialog: in its own window on Windows and
/// macOS (WebView2 and WebKit draw PDFs), with the default viewer on Linux.
fn print_pdf(app: &AppHandle, filename: &str, bytes: &[u8]) -> Result<(), String> {
    let name = Path::new(filename).file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_else(|| "document.pdf".into());
    let dir = std::env::temp_dir().join("river-print");
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let path = crate::free_name(&dir, &name);
    std::fs::write(&path, bytes).map_err(|e| e.to_string())?;
    if cfg!(target_os = "linux") {
        return app.opener().open_path(path.to_string_lossy(), None::<&str>).map_err(|e| e.to_string());
    }
    let url = Url::from_file_path(&path).map_err(|_| "bad path".to_string())?;
    let n = app.state::<Shell>().next_popup();
    let printed = AtomicBool::new(false);
    WebviewWindowBuilder::<Wry, AppHandle>::new(app, format!("print-{n}"), WebviewUrl::External(url))
        .title(&name)
        .inner_size(900.0, 1000.0)
        .on_page_load(move |w, p| {
            if p.event() == tauri::webview::PageLoadEvent::Finished && !printed.swap(true, Ordering::SeqCst) {
                let w = w.clone();
                // The PDF viewer draws after the load event.
                std::thread::spawn(move || {
                    std::thread::sleep(std::time::Duration::from_millis(700));
                    let _ = w.print();
                });
            }
        })
        .build()
        .map(|_| ())
        .map_err(|e| e.to_string())
}

fn on_main_thread<F: FnOnce(&AppHandle) + Send + 'static>(app: &AppHandle, f: F) {
    let a = app.clone();
    let _ = app.run_on_main_thread(move || f(&a));
}

#[tauri::command]
pub async fn river_shell(app: AppHandle, webview: tauri::Webview<Wry>, plugin: String, method: String, options: Value) -> Result<Value, String> {
    // Only the chosen server's own page, whatever capability is still around.
    let origin = app.state::<Shell>().origin().ok_or("no server")?;
    let page = webview.url().map_err(|e| e.to_string())?;
    // The main window, or one of its own windows (window.open of a server page).
    let label = webview.label();
    if !server::same_origin(&origin, &page) || !(label == MAIN || label.starts_with("popup-")) {
        return Err("not allowed".into());
    }
    #[cfg(debug_assertions)]
    eprintln!("[river] bridge {plugin}.{method} from {label}");
    let o = options;
    match (plugin.as_str(), method.as_str()) {
        ("RiverShell", "info") => Ok(json!({
            "platform": "desktop",
            "os": std::env::consts::OS,
            "version": app.package_info().version.to_string(),
            "build": app.package_info().version.to_string(),
        })),
        ("RiverShell", "takeLaunchAction") => {
            if label != MAIN {
                return Ok(json!({ "url": null }));
            }
            let bridge = app.state::<Bridge>();
            bridge.ready.store(true, Ordering::SeqCst);
            let url = bridge.pending.lock().ok().and_then(|mut p| p.take());
            Ok(json!({ "url": url }))
        }
        ("RiverShell", "setWidgetContext") => {
            let tiles: Vec<Value> = o
                .get("quickActions")
                .and_then(Value::as_array)
                .map(|a| {
                    a.iter()
                        .filter(|t| t.get("label").and_then(Value::as_str).is_some() && t.get("url").and_then(Value::as_str).is_some())
                        .take(24)
                        .cloned()
                        .collect()
                })
                .unwrap_or_default();
            let dir = app.state::<Shell>().config_dir.clone();
            save_tiles(&dir, &tiles);
            if let Ok(mut t) = app.state::<Bridge>().tiles.lock() {
                *t = tiles;
            }
            on_main_thread(&app, |a| {
                crate::refresh_menu(a);
            });
            crate::widgets::push_all(&app);
            Ok(json!({}))
        }
        ("RiverShell", "refreshWidgets") => {
            crate::widgets::push_all(&app);
            Ok(json!({}))
        }
        ("RiverShell", "changeServer") => {
            on_main_thread(&app, crate::change_server);
            Ok(json!({}))
        }
        ("RiverShell", "saveFile") => {
            let bytes = decode(&o)?;
            let name = opt_str(&o, "filename").unwrap_or_else(|| "document".into());
            let path = save_to_downloads(&app, &name, &bytes)?;
            let open = o.get("open").and_then(Value::as_bool).unwrap_or(false);
            if open && safe_to_open(&path) {
                let _ = app.opener().open_path(path.to_string_lossy(), None::<&str>);
            } else {
                let _ = app.opener().reveal_item_in_dir(&path);
            }
            Ok(json!({ "path": path.to_string_lossy() }))
        }
        // No share sheet every desktop has: the files go to Downloads, shown in their folder.
        ("RiverShell", "shareFiles") => {
            let files = o.get("files").and_then(Value::as_array).cloned().unwrap_or_default();
            let mut last = None;
            for f in files.iter().take(20) {
                let bytes = decode(f)?;
                let name = opt_str(f, "filename").unwrap_or_else(|| "document".into());
                last = Some(save_to_downloads(&app, &name, &bytes)?);
            }
            if let Some(p) = last {
                let _ = app.opener().reveal_item_in_dir(&p);
            } else if let Some(u) = opt_str(&o, "url").and_then(|u| Url::parse(&u).ok()).filter(|u| matches!(u.scheme(), "http" | "https")) {
                crate::open_outside(&app, u.as_str());
            }
            Ok(json!({}))
        }
        ("RiverShell", "printPdf") => {
            let bytes = decode(&o)?;
            let name = opt_str(&o, "filename").unwrap_or_else(|| "document.pdf".into());
            let (tx, rx) = std::sync::mpsc::channel();
            on_main_thread(&app, move |a| {
                let _ = tx.send(print_pdf(a, &name, &bytes));
            });
            rx.recv().map_err(|e| e.to_string())??;
            Ok(json!({}))
        }
        ("RiverShell", "printPage") => {
            let _ = webview.print();
            Ok(json!({}))
        }
        ("RiverShell", "notify") => {
            let title = opt_str(&o, "title").unwrap_or_else(|| "RIVER".into());
            let body = opt_str(&o, "body").unwrap_or_default();
            app.notification().builder().title(title).body(body).show().map_err(|e| e.to_string())?;
            Ok(json!({}))
        }
        // The phone-only plugins the page also calls: nothing to do on a desktop.
        ("SplashScreen", _) | ("SystemBars", _) | ("StatusBar", _) | ("Haptics", _) | ("Keyboard", _) => Ok(json!({})),
        _ => Err(format!("{plugin}.{method} is not available on the desktop")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_documents_open_by_themselves() {
        assert!(safe_to_open(Path::new("facture.PDF")));
        assert!(safe_to_open(Path::new("export.xlsx")));
        assert!(!safe_to_open(Path::new("setup.exe")));
        assert!(!safe_to_open(Path::new("run.sh")));
        assert!(!safe_to_open(Path::new("x.app")));
        assert!(!safe_to_open(Path::new("noext")));
    }

    #[test]
    fn the_bridge_is_the_desktop_platform() {
        assert!(SCRIPT.contains("getPlatform: function () { return 'desktop'; }"));
        assert!(SCRIPT.contains("window.top !== window"));
    }
}

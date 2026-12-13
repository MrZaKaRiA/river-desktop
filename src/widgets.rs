//! Desktop widgets: the Android home-screen widgets, on Windows and Linux.
//!
//! Neither desktop offers a widget surface an app can fill (the Windows 11
//! board takes only packaged Adaptive-Card providers), so a widget is a small
//! frameless window the person places on the desktop, optionally kept on top.
//! It shows the same blocks as the phone: GET /api/mobile/home-widgets/{key}
//! on the chosen server with the app's own session (the main window's
//! cookies), exactly what the signed-in person sees on the dashboard. The
//! server composes every figure; nothing is computed here.
//!
//! One block is the shell's own: `quick_actions`, the person's Quick actions
//! tiles as the page pushed them (bridge.rs, setWidgetContext), as on the
//! phone's Actions widget.
//!
//! Kept in widgets.json: each widget's blocks, whether it stays on top, and its
//! last snapshots (shown offline). Position and size: the window-state plugin.

use std::collections::HashMap;
use std::fs;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::Duration;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tauri::{AppHandle, Manager, WebviewUrl, WebviewWindowBuilder};

use crate::Shell;

const FILE: &str = "widgets.json";
pub const PREFIX: &str = "widget-";
/// The phone refreshes every 30 min (Android's floor); a desktop can afford 15.
pub const REFRESH: Duration = Duration::from_secs(15 * 60);
/// The block the shell draws itself (not asked of the server).
pub const QUICK_ACTIONS: &str = "quick_actions";

/// The Quick actions block, in the shape widget.html draws.
fn quick_actions_snap(app: &AppHandle) -> Option<Value> {
    let tiles = app.state::<crate::bridge::Bridge>().tiles.lock().ok()?.clone();
    if tiles.is_empty() {
        return None;
    }
    Some(json!({ "key": QUICK_ACTIONS, "title": crate::word("quick_actions"), "tiles": tiles }))
}

#[derive(Serialize, Deserialize, Clone, Default)]
pub struct Widget {
    pub id: u32,
    pub keys: Vec<String>,
    #[serde(default)]
    pub on_top: bool,
    #[serde(default)]
    pub snaps: HashMap<String, Value>,
}

#[derive(Default)]
pub struct Widgets {
    list: Mutex<Vec<Widget>>,
}

fn file(dir: &Path) -> PathBuf {
    dir.join(FILE)
}

impl Widgets {
    pub fn load(dir: &Path) -> Self {
        let list = fs::read_to_string(file(dir)).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default();
        Self { list: Mutex::new(list) }
    }

    fn save(&self, dir: &Path) {
        let Ok(list) = self.list.lock() else { return };
        if fs::create_dir_all(dir).is_ok() {
            if let Ok(json) = serde_json::to_string_pretty(&*list) {
                let _ = fs::write(file(dir), json);
            }
        }
    }

    fn get(&self, id: u32) -> Option<Widget> {
        self.list.lock().ok()?.iter().find(|w| w.id == id).cloned()
    }

    fn update(&self, dir: &Path, id: u32, f: impl FnOnce(&mut Widget)) {
        if let Ok(mut list) = self.list.lock() {
            if let Some(w) = list.iter_mut().find(|w| w.id == id) {
                f(w);
            }
        }
        self.save(dir);
    }

    /// Another server: the old one's figures must not show.
    pub fn forget_snapshots(&self, dir: &Path) {
        if let Ok(mut list) = self.list.lock() {
            list.iter_mut().for_each(|w| w.snaps.clear());
        }
        self.save(dir);
    }

    pub fn ids(&self) -> Vec<u32> {
        self.list.lock().map(|l| l.iter().map(|w| w.id).collect()).unwrap_or_default()
    }
}

fn label(id: u32) -> String {
    format!("{PREFIX}{id}")
}

pub fn id_of(label: &str) -> Option<u32> {
    label.strip_prefix(PREFIX)?.parse().ok()
}

// ------------------------------------------------------------------ read

/// HTTP status; 0 = no network or no server, -1 = not the widget API (a server from before it).
struct Answer {
    status: i32,
    body: Option<Value>,
}

/// The main window's cookies for this server, as a Cookie header. WebKit on
/// macOS answers `cookies_for_url` with nothing for some hosts (127.0.0.1, a
/// bare host): then every cookie of the window, kept to this host.
fn session_cookie(app: &AppHandle, origin: &tauri::Url) -> String {
    let Some(w) = app.get_webview_window(crate::MAIN) else { return String::new() };
    let mut list = w.cookies_for_url(origin.clone()).unwrap_or_default();
    if list.is_empty() {
        let host = origin.host_str().unwrap_or("").to_ascii_lowercase();
        list = w
            .cookies()
            .unwrap_or_default()
            .into_iter()
            .filter(|c| {
                let d = c.domain().unwrap_or("").trim_start_matches('.').to_ascii_lowercase();
                !d.is_empty() && (host == d || host.ends_with(&format!(".{d}")))
            })
            .collect();
    }
    list.iter().map(|c| format!("{}={}", c.name(), c.value())).collect::<Vec<_>>().join("; ")
}

/// GET {server}/api{path} with the main window's session, as the phone does
/// (HomeWidgets.fetch). Blocking: never on the UI thread.
fn fetch(app: &AppHandle, path: &str) -> Answer {
    let none = Answer { status: 0, body: None };
    let Some(origin) = app.state::<Shell>().origin() else { return none };
    let Ok(url) = origin.join(&format!("/api{path}")) else { return none };
    let cookie = session_cookie(app, &origin);
    #[cfg(debug_assertions)]
    eprintln!("[river] widget fetch {path}: {} cookie(s)", cookie.matches('=').count());
    let base = origin.as_str().trim_end_matches('/');
    let agent = crate::server::agent()
        .timeout_connect(Duration::from_secs(8))
        .timeout(Duration::from_secs(12))
        .redirects(0)
        .build();
    let mut req = agent
        .get(url.as_str())
        .set("Accept", "application/json")
        .set("X-Requested-With", "XMLHttpRequest")
        // Sanctum's stateful session: a request from the app's own origin.
        .set("Referer", &format!("{base}/"))
        .set("Origin", base);
    if !cookie.is_empty() {
        req = req.set("Cookie", &cookie);
    }
    let response = match req.call() {
        Ok(r) => r,
        Err(ureq::Error::Status(code, _)) => {
            #[cfg(debug_assertions)]
            eprintln!("[river] widget fetch {path}: {code}");
            return Answer { status: i32::from(code), body: None };
        }
        Err(_) => return none,
    };
    let status = i32::from(response.status());
    #[cfg(debug_assertions)]
    eprintln!("[river] widget fetch {path}: {status}");
    if !(200..300).contains(&status) {
        return Answer { status, body: None };
    }
    let mut text = String::new();
    if response.into_reader().take(512 * 1024).read_to_string(&mut text).is_err() {
        return none;
    }
    match serde_json::from_str::<Value>(&text) {
        Ok(v) => Answer { status, body: Some(v) },
        // 2xx but a web page: the server answers this path with its SPA.
        Err(_) => Answer { status: -1, body: None },
    }
}

/// Why a block could not be read now, worst first.
fn note_for(status: i32) -> (&'static str, u8) {
    match status {
        -1 => ("outdated", 3),
        401 | 419 => ("signed_out", 2),
        _ => ("offline", 1),
    }
}

/// What a widget window draws: its blocks (fresh, else the last snapshot) and a note.
fn view(w: &Widget, note: Option<&str>, refused: bool) -> Value {
    let snaps: Vec<&Value> = w.keys.iter().filter_map(|k| w.snaps.get(k)).collect();
    json!({
        "id": w.id,
        "keys": w.keys,
        "on_top": w.on_top,
        "snaps": snaps,
        "note": note,
        "refused": refused,
    })
}

fn refresh_now(app: &AppHandle, id: u32) -> Value {
    let widgets = app.state::<Widgets>();
    let dir = app.state::<Shell>().config_dir.clone();
    let Some(w) = widgets.get(id) else { return json!({ "missing": true }) };
    if app.state::<Shell>().origin().is_none() {
        return view(&w, Some("no_server"), false);
    }
    let mut fresh = HashMap::new();
    let (mut worst, mut note, mut refused) = (0u8, None, false);
    for key in &w.keys {
        if key == QUICK_ACTIONS {
            match quick_actions_snap(app) {
                Some(snap) => {
                    fresh.insert(key.clone(), snap);
                }
                None => refused = true,
            }
            continue;
        }
        let a = fetch(app, &format!("/mobile/home-widgets/{key}"));
        match a.body {
            Some(body) if (200..300).contains(&a.status) => {
                fresh.insert(key.clone(), body);
            }
            _ if a.status == 403 || a.status == 404 => refused = true,
            _ => {
                let (n, s) = note_for(a.status);
                if s > worst {
                    worst = s;
                    note = Some(n);
                }
            }
        }
    }
    widgets.update(&dir, id, |w| w.snaps.extend(fresh));
    let w = widgets.get(id).unwrap_or(w);
    view(&w, note, refused)
}

/// Draw a widget again from the network (off the UI thread).
pub fn push(app: &AppHandle, id: u32) {
    let app = app.clone();
    std::thread::spawn(move || {
        let v = refresh_now(&app, id);
        if let Some(win) = app.get_webview_window(&label(id)) {
            let _ = win.eval(format!("window.riverWidget && window.riverWidget.draw({v})"));
        }
    });
}

// --------------------------------------------------------------- windows

pub fn open_window(app: &AppHandle, id: u32) -> tauri::Result<()> {
    if let Some(w) = app.get_webview_window(&label(id)) {
        return w.set_focus();
    }
    let on_top = app.state::<Widgets>().get(id).map(|w| w.on_top).unwrap_or(false);
    WebviewWindowBuilder::new(app, label(id), WebviewUrl::App(format!("widget.html?id={id}").into()))
        .title("RIVER")
        .inner_size(320.0, 380.0)
        .min_inner_size(240.0, 160.0)
        .decorations(false)
        .skip_taskbar(true)
        .always_on_top(on_top)
        .on_navigation(|url| url.scheme() == "tauri" || url.host_str() == Some("tauri.localhost"))
        .build()?;
    Ok(())
}

/// A new widget (empty: its page opens on the block picker).
pub fn add(app: &AppHandle) {
    let widgets = app.state::<Widgets>();
    let dir = app.state::<Shell>().config_dir.clone();
    let id = {
        let Ok(mut list) = widgets.list.lock() else { return };
        let id = list.iter().map(|w| w.id).max().unwrap_or(0) + 1;
        list.push(Widget { id, ..Default::default() });
        id
    };
    widgets.save(&dir);
    if let Err(e) = open_window(app, id) {
        eprintln!("[river] could not open the widget: {e}");
    }
}

/// Every widget again (new tiles, the page asked, signed in).
pub fn push_all(app: &AppHandle) {
    for id in app.state::<Widgets>().ids() {
        push(app, id);
    }
}

pub fn open_all(app: &AppHandle) {
    for id in app.state::<Widgets>().ids() {
        let _ = open_window(app, id);
    }
}

/// Every open widget, every REFRESH.
pub fn start_refresh_loop(app: &AppHandle) {
    let app = app.clone();
    std::thread::spawn(move || loop {
        std::thread::sleep(REFRESH);
        for id in app.state::<Widgets>().ids() {
            push(&app, id);
        }
    });
}

// -------------------------------------------------------------- commands
// Called only by the bundled widget.html (the server's pages have no IPC).

/// The last snapshots at once (no network), drawn while the fresh ones load.
#[tauri::command]
pub fn widget_cached(app: AppHandle, id: u32) -> Value {
    match app.state::<Widgets>().get(id) {
        Some(w) => view(&w, None, false),
        None => json!({ "missing": true }),
    }
}

#[tauri::command]
pub async fn widget_state(app: AppHandle, id: u32) -> Value {
    tauri::async_runtime::spawn_blocking(move || refresh_now(&app, id)).await.unwrap_or(Value::Null)
}

/// The blocks this person may place (the server's catalogue, `available` per person).
#[tauri::command]
pub async fn widget_catalogue(app: AppHandle) -> Value {
    tauri::async_runtime::spawn_blocking(move || {
        let a = fetch(&app, "/mobile/home-widgets");
        let mut cat = match a.body {
            Some(b) if (200..300).contains(&a.status) => b,
            _ => json!({ "error": note_for(a.status).0, "status": a.status }),
        };
        // The shell's own block, offered once the page has sent the tiles.
        let ours = json!({
            "key": QUICK_ACTIONS,
            "title": crate::word("quick_actions"),
            "description": crate::word("quick_actions_desc"),
            "available": quick_actions_snap(&app).is_some(),
        });
        match cat.get_mut("widgets").and_then(Value::as_array_mut) {
            Some(list) => list.push(ours),
            None if quick_actions_snap(&app).is_some() => cat = json!({ "widgets": [ours] }),
            None => {}
        }
        cat
    })
    .await
    .unwrap_or(Value::Null)
}

#[tauri::command]
pub fn widget_save(app: AppHandle, id: u32, keys: Vec<String>) {
    let keys: Vec<String> = keys
        .into_iter()
        .filter(|k| !k.is_empty() && k.bytes().all(|b| b.is_ascii_lowercase() || b == b'_'))
        .take(8)
        .collect();
    let dir = app.state::<Shell>().config_dir.clone();
    app.state::<Widgets>().update(&dir, id, |w| {
        w.snaps.retain(|k, _| keys.contains(k));
        w.keys = keys;
    });
    push(&app, id);
}

#[tauri::command]
pub fn widget_pin(app: AppHandle, id: u32, on_top: bool) {
    let dir = app.state::<Shell>().config_dir.clone();
    app.state::<Widgets>().update(&dir, id, |w| w.on_top = on_top);
    if let Some(win) = app.get_webview_window(&label(id)) {
        let _ = win.set_always_on_top(on_top);
    }
}

#[tauri::command]
pub fn widget_close(app: AppHandle, id: u32) {
    let dir = app.state::<Shell>().config_dir.clone();
    let widgets = app.state::<Widgets>();
    if let Ok(mut list) = widgets.list.lock() {
        list.retain(|w| w.id != id);
    }
    widgets.save(&dir);
    if let Some(win) = app.get_webview_window(&label(id)) {
        let _ = win.close();
    }
}

/// A block's link or a tile (an app path such as /treasury, or `river:palette`)
/// opens in the main window — without a reload when the page listens.
#[tauri::command]
pub fn widget_open(app: AppHandle, path: String) {
    crate::bridge::launch(&app, &path);
}

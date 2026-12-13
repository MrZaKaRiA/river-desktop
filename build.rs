//! The connect page (web/index.html) is the phone apps' own, copied from the
//! RIVER repo's public/mobile/index.html by scripts/sync-connect-page.sh.

fn main() {
    // The app's commands are allowed only where a capability grants them:
    // the widget commands to the bundled widget windows (capabilities/widgets.json),
    // `river_shell` to the chosen server (bridge::allow_server, at run time).
    tauri_build::try_build(tauri_build::Attributes::new().app_manifest(tauri_build::AppManifest::new().commands(&[
        "widget_cached",
        "widget_state",
        "widget_catalogue",
        "widget_save",
        "widget_pin",
        "widget_close",
        "widget_open",
        "river_shell",
    ])))
    .expect("tauri build");
}

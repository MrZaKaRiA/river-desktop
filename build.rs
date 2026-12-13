//! The connect page is the phone apps' own (public/mobile/index.html, one
//! source): copied next to the widget page so both are bundled.
use std::path::Path;

fn main() {
    let src = Path::new("../../public/mobile/index.html");
    println!("cargo:rerun-if-changed={}", src.display());
    std::fs::copy(src, "web/index.html").expect("public/mobile/index.html");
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

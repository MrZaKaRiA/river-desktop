//! The connect page is the phone apps' own (public/mobile/index.html, one
//! source): copied next to the widget page so both are bundled.
use std::path::Path;

fn main() {
    let src = Path::new("../../public/mobile/index.html");
    println!("cargo:rerun-if-changed={}", src.display());
    std::fs::copy(src, "web/index.html").expect("public/mobile/index.html");
    tauri_build::build()
}

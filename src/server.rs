//! The RIVER server this app opens: the address typed on the connect page,
//! checked and kept — the same rules as the Android app's ServerStore.java.

use std::fs;
use std::path::{Path, PathBuf};
use std::time::Duration;

use serde::{Deserialize, Serialize};
use url::Url;

const FILE: &str = "server.json";

#[derive(Serialize, Deserialize)]
struct Stored {
    origin: String,
}

/// « erp.shi.co.ma », « https://erp.shi.co.ma/login » → `https://erp.shi.co.ma`.
///
/// HTTPS only: a session cookie and a password never cross the network in
/// clear. `allow_http` is for a developer's own machine (`RIVER_SERVER_URL`
/// in a debug build), never for an address a user typed.
pub fn normalise(input: &str, allow_http: bool) -> Option<Url> {
    let s = input.trim();
    if s.is_empty() {
        return None;
    }
    let with_scheme = if s.contains("://") { s.to_string() } else { format!("https://{s}") };
    let u = Url::parse(&with_scheme).ok()?;
    let scheme = u.scheme();
    if scheme != "https" && !(allow_http && scheme == "http") {
        return None;
    }
    if !u.username().is_empty() || u.password().is_some() {
        return None;
    }
    let host = u.host_str()?.to_ascii_lowercase();
    let local = allow_http && (host == "localhost" || host.parse::<std::net::IpAddr>().is_ok());
    if !host.contains('.') && !local {
        return None;
    }
    let port = u.port().map(|p| format!(":{p}")).unwrap_or_default();
    Url::parse(&format!("{scheme}://{host}{port}/")).ok()
}

/// Is a RIVER server answering there? Its `/ready` endpoint answers JSON with
/// a `status` (200 ready, 503 degraded — still RIVER). Blocking: call it off
/// the UI thread.
pub fn looks_like_river(origin: &Url) -> bool {
    let Ok(ready) = origin.join("/ready") else { return false };
    let agent = agent().timeout_connect(Duration::from_secs(10)).timeout(Duration::from_secs(15)).build();
    let response = match agent.get(ready.as_str()).set("Accept", "application/json").call() {
        Ok(r) => r,
        Err(ureq::Error::Status(503, r)) => r,
        Err(e) => {
            eprintln!("[river] no RIVER server at {origin}: {e}");
            return false;
        }
    };
    let mut body = String::new();
    use std::io::Read;
    if response.into_reader().take(64 * 1024).read_to_string(&mut body).is_err() {
        return false;
    }
    serde_json::from_str::<serde_json::Value>(&body)
        .map(|v| v.get("status").is_some())
        .unwrap_or(false)
}

/// HTTP over rustls (TLS 1.2 and 1.3 on every system: a server that accepts
/// only TLS 1.3 is reached too, which the macOS and Windows 10 system TLS
/// cannot do), with the system's own certificate checks
/// (rustls-platform-verifier: Keychain, Windows store, the Linux CA bundle),
/// so a company's own root or proxy certificate is trusted as in its browsers.
pub fn agent() -> ureq::AgentBuilder {
    let builder = ureq::AgentBuilder::new();
    match tls_config() {
        Ok(tls) => builder.tls_config(std::sync::Arc::new(tls)),
        Err(e) => {
            eprintln!("[river] TLS set-up failed, using built-in roots: {e}");
            builder
        }
    }
}

// ring is the provider ureq's rustls already carries, and it builds on every
// runner without CMake or NASM. Its rustls deprecation is about post-quantum
// key exchange, which none of the servers RIVER talks to offers.
#[allow(deprecated)]
fn tls_config() -> Result<rustls::ClientConfig, rustls::Error> {
    use rustls_platform_verifier::BuilderVerifierExt;
    Ok(rustls::ClientConfig::builder_with_provider(std::sync::Arc::new(rustls::crypto::ring::default_provider()))
        .with_safe_default_protocol_versions()?
        .with_platform_verifier()?
        .with_no_client_auth())
}

fn file(dir: &Path) -> PathBuf {
    dir.join(FILE)
}

pub fn load(dir: &Path) -> Option<Url> {
    let raw = fs::read_to_string(file(dir)).ok()?;
    let stored: Stored = serde_json::from_str(&raw).ok()?;
    normalise(&stored.origin, false)
}

pub fn save(dir: &Path, origin: &Url) -> std::io::Result<()> {
    fs::create_dir_all(dir)?;
    let json = serde_json::to_string_pretty(&Stored { origin: origin.as_str().trim_end_matches('/').to_string() })?;
    fs::write(file(dir), json)
}

pub fn clear(dir: &Path) {
    let _ = fs::remove_file(file(dir));
}

/// Same scheme, host and port: a page of the chosen server.
pub fn same_origin(a: &Url, b: &Url) -> bool {
    a.scheme() == b.scheme() && a.host_str() == b.host_str() && a.port_or_known_default() == b.port_or_known_default()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn normalises_like_the_phone_app() {
        let n = |s| normalise(s, false).map(|u| u.to_string());
        assert_eq!(n("erp.shi.co.ma").as_deref(), Some("https://erp.shi.co.ma/"));
        assert_eq!(n(" https://ERP.shi.co.ma/login ").as_deref(), Some("https://erp.shi.co.ma/"));
        assert_eq!(n("https://erp.shi.co.ma:8443/x").as_deref(), Some("https://erp.shi.co.ma:8443/"));
        assert_eq!(n("http://erp.shi.co.ma"), None);
        assert_eq!(n("localhost"), None);
        assert_eq!(n("https://user:pw@erp.shi.co.ma"), None);
        assert_eq!(n("ftp://erp.shi.co.ma"), None);
        assert_eq!(n(""), None);
    }

    #[test]
    fn http_only_for_a_developer_override() {
        assert_eq!(normalise("http://127.0.0.1:8000", true).unwrap().as_str(), "http://127.0.0.1:8000/");
        assert_eq!(normalise("http://localhost:8000", true).unwrap().as_str(), "http://localhost:8000/");
    }

    #[test]
    fn keeps_and_forgets() {
        let dir = std::env::temp_dir().join(format!("river-desktop-test-{}", std::process::id()));
        let origin = normalise("erp.example.ma", false).unwrap();
        save(&dir, &origin).unwrap();
        assert_eq!(load(&dir), Some(origin));
        clear(&dir);
        assert_eq!(load(&dir), None);
        let _ = fs::remove_dir_all(dir);
    }
}

#[cfg(test)]
mod live {
    #[test]
    #[ignore]
    fn live_servers_answer() {
        for h in ["https://river.mrzakaria.com", "https://riverdev.mrzakaria.com", "https://river.gmab.ma", "https://river.shi.co.ma"] {
            let u = url::Url::parse(h).unwrap();
            eprintln!("{h}: {}", super::looks_like_river(&u));
            assert!(super::looks_like_river(&u), "{h} must answer");
        }
    }

    /// The certificate checks stay on: a bad certificate is never accepted.
    #[test]
    #[ignore]
    fn bad_certificates_are_refused() {
        let agent = super::agent().build();
        for h in ["https://expired.badssl.com/", "https://self-signed.badssl.com/", "https://wrong.host.badssl.com/", "https://untrusted-root.badssl.com/"] {
            let r = agent.get(h).call();
            eprintln!("{h}: {}", if r.is_err() { "refused" } else { "ACCEPTED" });
            assert!(r.is_err(), "{h} must be refused");
        }
        assert!(agent.get("https://tls-v1-2.badssl.com:1012/").call().is_ok(), "TLS 1.2 still works");
    }
}

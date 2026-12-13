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

/// The origins to try for what the person typed: any address where RIVER
/// runs. http or https, a name with or without a dot, an IP (v4 or v6), a
/// port; the path, query and any `user:pass@` are dropped (RIVER runs at the
/// origin root). Typed without a scheme: https first, then http.
pub fn candidates(input: &str) -> Vec<Url> {
    let s = input.trim();
    if s.is_empty() || s.chars().any(char::is_whitespace) {
        return Vec::new();
    }
    let schemes: &[&str] = match s.split_once("://") {
        Some((scheme, _)) if scheme.eq_ignore_ascii_case("https") => &["https"],
        Some((scheme, _)) if scheme.eq_ignore_ascii_case("http") => &["http"],
        Some(_) => return Vec::new(),
        None => &["https", "http"],
    };
    let rest = s.split_once("://").map(|(_, r)| r).unwrap_or(s);
    schemes
        .iter()
        .filter_map(|scheme| origin_of(&Url::parse(&format!("{scheme}://{rest}")).ok()?))
        .collect()
}

/// `scheme://host[:port]/` of a URL (the default port left out).
pub fn origin_of(u: &Url) -> Option<Url> {
    if !matches!(u.scheme(), "http" | "https") {
        return None;
    }
    let host = match u.host()? {
        url::Host::Ipv6(ip) => format!("[{ip}]"),
        h => h.to_string().to_ascii_lowercase(),
    };
    let port = u.port().map(|p| format!(":{p}")).unwrap_or_default();
    Url::parse(&format!("{}://{host}{port}/", u.scheme())).ok()
}

/// The first origin to try (the saved one, a developer's override).
pub fn normalise(input: &str) -> Option<Url> {
    candidates(input).into_iter().next()
}

/// What answers at an address.
#[derive(Debug, PartialEq)]
pub enum Check {
    /// RIVER, at this origin (after redirects: `http://x` → `https://x`).
    River(Url),
    /// Something answers, but it is not RIVER.
    NotRiver,
    /// Nothing answers (name unknown, refused, timeout).
    Unreachable,
    /// The server's certificate is not trusted (expired, self-signed, wrong name).
    Certificate,
}

impl Check {
    /// The connect page's name for a failure.
    pub fn reason(&self) -> &'static str {
        match self {
            Check::River(_) => "",
            Check::NotRiver => "not_river",
            Check::Unreachable => "unreachable",
            Check::Certificate => "certificate",
        }
    }
}

/// Check what the person typed: each candidate origin in turn (https, then
/// http when no scheme was typed and https cannot connect at all).
/// Blocking: call it off the UI thread.
pub fn check(input: &str) -> Check {
    let mut last = Check::Unreachable;
    for origin in candidates(input) {
        match check_origin(&origin) {
            Check::Unreachable => last = Check::Unreachable,
            other => return other,
        }
    }
    last
}

/// Is RIVER answering at this origin? `/ready` answers JSON with a `status`
/// (200 ready, 503 degraded, whatever the HTTP status); if it is blocked or
/// missing, the sign-in page carries RIVER's marks. Redirects are followed and
/// the origin RIVER finally answers at is returned.
pub fn check_origin(origin: &Url) -> Check {
    let agent = agent().timeout_connect(Duration::from_secs(10)).timeout(Duration::from_secs(15)).redirects(5).build();
    let fetch = |path: &str, accept: &str| -> Result<(Url, String), Check> {
        let url = origin.join(path).map_err(|_| Check::Unreachable)?;
        let response = match agent.get(url.as_str()).set("Accept", accept).call() {
            Ok(r) => r,
            Err(ureq::Error::Status(_, r)) => r,
            Err(ureq::Error::Transport(t)) => {
                eprintln!("[river] {url}: {t}");
                return Err(if is_certificate_error(&t) { Check::Certificate } else { Check::Unreachable });
            }
        };
        let final_url = Url::parse(response.get_url()).unwrap_or(url);
        let mut body = String::new();
        use std::io::Read;
        let _ = response.into_reader().take(256 * 1024).read_to_string(&mut body);
        Ok((final_url, body))
    };
    let (ready_url, body) = match fetch("/ready", "application/json") {
        Ok(r) => r,
        Err(e) => return e,
    };
    if serde_json::from_str::<serde_json::Value>(&body).map(|v| v.get("status").is_some()).unwrap_or(false) {
        return origin_of(&ready_url).map(Check::River).unwrap_or(Check::NotRiver);
    }
    match fetch("/login", "text/html") {
        Ok((login_url, html)) if is_river_page(&html) => origin_of(&login_url).map(Check::River).unwrap_or(Check::NotRiver),
        Ok(_) => Check::NotRiver,
        Err(e) => e,
    }
}

/// RIVER's pages carry `<meta name="river:version">` and the app title RIVER.
fn is_river_page(html: &str) -> bool {
    html.contains(r#"<meta name="river:version""#) || html.contains(r#"name="apple-mobile-web-app-title" content="RIVER""#)
}

fn is_certificate_error(t: &ureq::Transport) -> bool {
    let mut source: Option<&(dyn std::error::Error + 'static)> = std::error::Error::source(t);
    while let Some(e) = source {
        if let Some(r) = e.downcast_ref::<rustls::Error>() {
            return matches!(r, rustls::Error::InvalidCertificate(_) | rustls::Error::NoCertificatesPresented);
        }
        if let Some(io) = e.downcast_ref::<std::io::Error>() {
            if let Some(r) = io.get_ref().and_then(|i| i.downcast_ref::<rustls::Error>()) {
                return matches!(r, rustls::Error::InvalidCertificate(_) | rustls::Error::NoCertificatesPresented);
            }
        }
        source = e.source();
    }
    t.to_string().to_ascii_lowercase().contains("certificate")
}

/// Kept for the callers that only need yes/no on a saved origin.
pub fn looks_like_river(origin: &Url) -> bool {
    matches!(check_origin(origin), Check::River(_))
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
    normalise(&stored.origin)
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
    fn takes_any_address_where_river_runs() {
        let c = |s: &str| candidates(s).iter().map(|u| u.to_string()).collect::<Vec<_>>();
        assert_eq!(c("erp.shi.co.ma"), ["https://erp.shi.co.ma/", "http://erp.shi.co.ma/"]);
        assert_eq!(c(" https://ERP.shi.co.ma/login?x=1#y "), ["https://erp.shi.co.ma/"]);
        assert_eq!(c("https://erp.shi.co.ma:8443/x"), ["https://erp.shi.co.ma:8443/"]);
        assert_eq!(c("https://erp.shi.co.ma:443/"), ["https://erp.shi.co.ma/"]);
        assert_eq!(c("http://river.gmab.ma"), ["http://river.gmab.ma/"]);
        assert_eq!(c("HTTP://river.gmab.ma"), ["http://river.gmab.ma/"]);
        assert_eq!(c("localhost:8060"), ["https://localhost:8060/", "http://localhost:8060/"]);
        assert_eq!(c("127.0.0.1:8060"), ["https://127.0.0.1:8060/", "http://127.0.0.1:8060/"]);
        assert_eq!(c("river"), ["https://river/", "http://river/"]);
        assert_eq!(c("http://[::1]:8060/"), ["http://[::1]:8060/"]);
        assert_eq!(c("https://user:pw@erp.shi.co.ma"), ["https://erp.shi.co.ma/"]);
        assert!(c("ftp://erp.shi.co.ma").is_empty());
        assert!(c("").is_empty());
        assert!(c("erp shi").is_empty());
    }

    #[test]
    fn keeps_and_forgets() {
        let dir = std::env::temp_dir().join(format!("river-desktop-test-{}", std::process::id()));
        let origin = normalise("erp.example.ma").unwrap();
        save(&dir, &origin).unwrap();
        assert_eq!(load(&dir), Some(origin));
        clear(&dir);
        assert_eq!(load(&dir), None);
        let _ = fs::remove_dir_all(dir);
    }
}

#[cfg(test)]
mod live {
    use super::{check, Check};

    fn river(s: &str) -> Check {
        Check::River(url::Url::parse(s).unwrap())
    }

    /// The owner's matrix: every address where RIVER runs is accepted, at the
    /// origin it finally answers at; every other answer says why.
    #[test]
    #[ignore]
    fn the_address_matrix() {
        let cases = [
            ("river.mrzakaria.com", river("https://river.mrzakaria.com/")),
            ("https://riverdev.mrzakaria.com/login?x=1", river("https://riverdev.mrzakaria.com/")),
            ("river.gmab.ma", river("https://river.gmab.ma/")),
            ("RIVER.SHI.CO.MA ", river("https://river.shi.co.ma/")),
            ("http://river.gmab.ma", river("https://river.gmab.ma/")),
            ("http://river.mrzakaria.com", river("https://river.mrzakaria.com/")),
            ("expired.badssl.com", Check::Certificate),
            ("self-signed.badssl.com", Check::Certificate),
            ("wrong.host.badssl.com", Check::Certificate),
            ("untrusted-root.badssl.com", Check::Certificate),
            ("example.com", Check::NotRiver),
            ("nothing.invalid", Check::Unreachable),
            ("127.0.0.1:1", Check::Unreachable),
        ];
        let mut failed = Vec::new();
        for (typed, want) in cases {
            let got = check(typed);
            eprintln!("{typed:45} → {got:?}");
            if got != want {
                failed.push(format!("{typed}: got {got:?}, want {want:?}"));
            }
        }
        // The owner's local RIVER over plain http, when it is running.
        if std::net::TcpStream::connect("127.0.0.1:8060").is_ok() {
            for typed in ["http://127.0.0.1:8060", "127.0.0.1:8060", "localhost:8060"] {
                let got = check(typed);
                eprintln!("{typed:45} → {got:?}");
                if !matches!(got, Check::River(ref u) if u.scheme() == "http") {
                    failed.push(format!("{typed}: got {got:?}"));
                }
            }
        }
        assert!(failed.is_empty(), "{failed:#?}");
    }

    /// TLS 1.2-only servers still connect (not RIVER, but they answer).
    #[test]
    #[ignore]
    fn tls12_still_connects() {
        assert!(super::agent().build().get("https://tls-v1-2.badssl.com:1012/").call().is_ok());
    }
}

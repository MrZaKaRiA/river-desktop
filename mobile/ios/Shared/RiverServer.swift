import Foundation

/// Which RIVER instance this phone opens, and how it is read. Nothing is
/// built into the app: the first launch asks for the address, the person
/// signs in on that server's own login page (user, password, 2FA), and the
/// address is kept (SharedStore.server). Same rules as the Android app's
/// ServerStore.java.
enum RiverServer {

    /// « erp.shi.co.ma », « https://erp.shi.co.ma/login » → « https://erp.shi.co.ma ».
    /// HTTPS only: a session cookie and a password never cross the network in clear.
    static func normalise(_ input: String) -> String? {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = "https://" + s }
        guard let u = URLComponents(string: s), let host = u.host?.lowercased() else { return nil }
        #if DEBUG
        // Debug builds only: a RIVER running on this Mac, for the Simulator.
        if u.scheme?.lowercased() == "http", isLoopback(host) {
            return "http://\(host)" + (u.port.map { ":\($0)" } ?? "")
        }
        #endif
        guard u.scheme?.lowercased() == "https", host.contains(".") else { return nil }
        let port = (u.port != nil && u.port != 443) ? ":\(u.port!)" : ""
        return "https://\(host)\(port)"
    }

    /// Is a RIVER server answering there? Its /ready endpoint answers JSON
    /// with a `status` (200 ready, 503 degraded — still RIVER).
    static func looksLikeRiver(_ origin: String) async -> Bool {
        guard let url = URL(string: origin + "/ready") else { return false }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await URLSession(configuration: .ephemeral).data(for: req),
              let http = resp as? HTTPURLResponse, http.statusCode == 200 || http.statusCode == 503,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return obj["status"] != nil
    }

    /// A path of the chosen instance as a URL (nil for another site, or none chosen).
    static func url(forPath path: String, origin: String? = SharedStore.server) -> URL? {
        guard let origin, path.hasPrefix("/"), !path.hasPrefix("//") else { return nil }
        return URL(string: origin + path)
    }

    /// Same instance? (host and port) — the shell never lets a link, a
    /// notification or a widget send it to another site.
    static func isSameOrigin(_ url: URL, as origin: String? = SharedStore.server) -> Bool {
        guard let origin, let o = URL(string: origin), let scheme = o.scheme, url.scheme == scheme else { return false }
        let fallback = scheme == "http" ? 80 : 443
        return url.host?.lowercased() == o.host?.lowercased() && (url.port ?? fallback) == (o.port ?? fallback)
    }

    static func isLoopback(_ host: String) -> Bool {
        host == "localhost" || host == "127.0.0.1" || host == "::1"
    }
}

/// Reads the widget API with the app's session (the widgets run in their
/// own process, without the WKWebView): the cookie header the app saved,
/// plus what Sanctum needs to treat it as its own SPA (Origin, Referer),
/// the company and language the page last showed.
enum RiverAPI {

    enum Failure: Error, Equatable {
        /// No server chosen yet.
        case noServer
        /// Never signed in on this phone (no session saved).
        case noSession
        /// No network, or the server does not answer.
        case offline
        /// 401 / 419 / a redirect to the login page.
        case signedOut
        /// 403 / 404: not for this person (role, module).
        case refused
        /// 2xx but a web page: the server predates the widget API.
        case outdated
    }

    final class NoRedirect: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.timeoutIntervalForRequest = 8
        c.timeoutIntervalForResource = 12
        return URLSession(configuration: c, delegate: NoRedirect(), delegateQueue: nil)
    }()

    /// A request to `path` (from the server root, e.g. « /api/voice/ask »)
    /// made the way the page makes it: the saved session cookie, the RIVER
    /// origin (Sanctum's stateful SPA check), the XSRF token from that cookie
    /// (needed for anything but GET), the company and language the page last
    /// showed. Used by the widgets and by Siri's App Intents.
    static func sessionRequest(_ path: String, method: String = "GET") -> Result<URLRequest, Failure> {
        guard let origin = SharedStore.server, let url = URL(string: origin + path) else { return .failure(.noServer) }
        guard let cookies = SharedStore.session?.cookieHeader, !cookies.isEmpty else { return .failure(.noSession) }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(cookies, forHTTPHeaderField: "Cookie")
        req.setValue(origin + "/", forHTTPHeaderField: "Referer")
        req.setValue(origin, forHTTPHeaderField: "Origin")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        if let xsrf = cookie("XSRF-TOKEN", in: cookies) {
            req.setValue(xsrf, forHTTPHeaderField: "X-XSRF-TOKEN")
        }
        if let ctx = SharedStore.context {
            if !ctx.companyId.isEmpty { req.setValue(ctx.companyId, forHTTPHeaderField: "X-Company-Id") }
            if !ctx.locale.isEmpty {
                req.setValue(ctx.locale, forHTTPHeaderField: "X-Locale")
                req.setValue(ctx.locale, forHTTPHeaderField: "Accept-Language")
            }
        }
        return .success(req)
    }

    /// One cookie's value from a « a=1; b=2 » header, percent-decoded (Laravel
    /// writes XSRF-TOKEN URL-encoded and expects it decoded in the header).
    static func cookie(_ name: String, in header: String) -> String? {
        for part in header.split(separator: ";") {
            let pair = part.trimmingCharacters(in: .whitespaces)
            guard pair.hasPrefix(name + "=") else { continue }
            let raw = String(pair.dropFirst(name.count + 1))
            return raw.removingPercentEncoding ?? raw
        }
        return nil
    }

    static func get<T: Decodable>(_ path: String, as type: T.Type) async -> Result<T, Failure> {
        let req: URLRequest
        switch sessionRequest("/api" + path) {
        case .success(let r): req = r
        case .failure(let f): return .failure(f)
        }
        guard let (data, resp) = try? await session.data(for: req), let http = resp as? HTTPURLResponse else {
            return .failure(.offline)
        }
        switch http.statusCode {
        case 200..<300:
            let decoder = JSONDecoder()
            if let value = try? decoder.decode(T.self, from: data) { return .success(value) }
            return .failure(.outdated)
        case 300..<400, 401, 419: return .failure(.signedOut)
        case 403, 404: return .failure(.refused)
        default: return .failure(.offline)
        }
    }

    /// The blocks this person may see.
    static func catalog() async -> Result<[CatalogEntry], Failure> {
        struct Body: Decodable { var widgets: [CatalogEntry] }
        let r = await get("/mobile/home-widgets", as: Body.self)
        if case .success(let body) = r { SharedStore.catalog = body.widgets }
        return r.map(\.widgets)
    }

    /// One block, read now; kept as the offline copy.
    static func snapshot(_ key: String) async -> Result<WidgetSnapshot, Failure> {
        let safe = key.filter { $0.isLetter || $0 == "_" }
        var r = await get("/mobile/home-widgets/" + safe, as: WidgetSnapshot.self)
        if case .success(var snap) = r {
            snap.readAt = Date()
            SharedStore.save(snap)
            r = .success(snap)
        }
        return r
    }
}

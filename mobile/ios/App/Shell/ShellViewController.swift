import SafariServices
import SwiftUI
import UIKit
import WebKit
import WidgetKit

/// The window's root: the RIVER page in a WKWebView, or — before a server
/// is chosen, or when it does not answer — the app's own SwiftUI screens.
///
/// - Edge to edge: the page draws under the status bar and the Home
///   indicator and keeps clear of them with env(safe-area-inset-*) (its
///   viewport is viewport-fit=cover), exactly as in Safari.
/// - The status bar follows the PAGE's light/dark (SystemBars.setStyle).
/// - Back/forward swipes walk the page's history.
/// - Dynamic Type scales the page (pageZoom), the screens use text styles.
/// - Any size, any orientation: iPhone, iPad windows, the iPhone Duo's outer
///   and inner screens — the page is responsive, the screens adapt to the
///   size class.
final class ShellViewController: UIViewController {

    enum Screen: Equatable { case connect, web(origin: String), unreachable(origin: String) }

    private(set) var screen: Screen = .connect
    private var webView: WKWebView?
    private var bridge: ShellBridge?
    private var hosted: UIViewController?
    private var cover: UIViewController?
    private var pendingLink: RiverLink?
    /// What the page says it shows: .lightContent on a dark page.
    var pageStatusBarStyle: UIStatusBarStyle = .default {
        didSet { setNeedsStatusBarAppearanceUpdate() }
    }
    private var lastSessionSave = Date.distantPast

    init(initialLink: RiverLink?) {
        pendingLink = initialLink
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        if case .web = screen { return pageStatusBarStyle }
        return .default
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(named: "ShellBackground")
        if pendingLink == .changeServer {
            pendingLink = nil
            SharedStore.forgetServer()
        }
        if let origin = SharedStore.server {
            showWeb(origin: origin)
        } else {
            showConnect()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(textSizeChanged),
                                               name: UIContentSizeCategory.didChangeNotification, object: nil)
    }

    // MARK: screens

    func showConnect(error: String? = nil) {
        tearDownWeb()
        screen = .connect
        host(ConnectView(onConnected: { [weak self] origin in
            SharedStore.server = origin
            self?.showWeb(origin: origin)
        }))
        setNeedsStatusBarAppearanceUpdate()
    }

    private func showUnreachable(origin: String) {
        tearDownWeb()
        screen = .unreachable(origin: origin)
        host(UnreachableView(host: URL(string: origin)?.host ?? origin,
                             onRetry: { [weak self] in self?.showWeb(origin: origin) },
                             onChangeServer: { [weak self] in self?.changeServer() }))
        setNeedsStatusBarAppearanceUpdate()
    }

    func showWeb(origin: String) {
        removeHosted()
        screen = .web(origin: origin)
        let web = makeWebView()
        view.addSubview(web)
        web.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: view.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        webView = web
        showCover()
        var start = URL(string: origin)!
        if case .open(let path) = pendingLink, let url = RiverServer.url(forPath: path, origin: origin) {
            start = url
            pendingLink = nil
        }
        web.load(URLRequest(url: start))
        setNeedsStatusBarAppearanceUpdate()
    }

    /// « Changer de serveur »: forget this server (and what was read from it), ask again.
    func changeServer() {
        SharedStore.forgetServer()
        WidgetCenter.shared.reloadAllTimelines()
        showConnect()
    }

    private func host<V: View>(_ root: V) {
        removeHosted()
        let vc = UIHostingController(rootView: root)
        vc.view.backgroundColor = .clear
        addChild(vc)
        view.addSubview(vc.view)
        vc.view.frame = view.bounds
        vc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        vc.didMove(toParent: self)
        hosted = vc
    }

    private func removeHosted() {
        hosted?.willMove(toParent: nil)
        hosted?.view.removeFromSuperview()
        hosted?.removeFromParent()
        hosted = nil
    }

    private func tearDownWeb() {
        hideCover(animated: false)
        guard let web = webView else { return }
        web.configuration.userContentController.removeAllScriptMessageHandlers()
        web.stopLoading()
        web.removeFromSuperview()
        webView = nil
        bridge = nil
    }

    /// The wordmark on the shell's background until the page has drawn —
    /// no white flash, no half-built page.
    private func showCover() {
        let vc = UIHostingController(rootView: LaunchCover())
        vc.view.backgroundColor = .clear
        addChild(vc)
        view.addSubview(vc.view)
        vc.view.frame = view.bounds
        vc.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        vc.didMove(toParent: self)
        cover = vc
        // Never stuck behind it: the page has 6 s to say it is up.
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in self?.hideCover(animated: true) }
    }

    func hideCover(animated: Bool) {
        guard let vc = cover else { return }
        cover = nil
        let remove = {
            vc.willMove(toParent: nil)
            vc.view.removeFromSuperview()
            vc.removeFromParent()
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else { remove(); return }
        UIView.animate(withDuration: 0.25, animations: { vc.view.alpha = 0 }, completion: { _ in remove() })
    }

    // MARK: the web view

    private func makeWebView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.applicationNameForUserAgent = "RIVERShell/iOS"
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.dataDetectorTypes = []
        config.defaultWebpagePreferences.preferredContentMode = .mobile
        config.preferences.isElementFullscreenEnabled = true

        let bridge = ShellBridge(shell: self)
        self.bridge = bridge
        let ucc = config.userContentController
        ucc.addScriptMessageHandler(bridge, contentWorld: .page, name: ShellBridge.handlerName)
        ucc.addUserScript(WKUserScript(source: ShellBridge.script, injectionTime: .atDocumentStart,
                                       forMainFrameOnly: true, in: .page))

        let web = WKWebView(frame: view.bounds, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.allowsLinkPreview = true
        web.isOpaque = false
        web.backgroundColor = UIColor(named: "ShellBackground")
        web.underPageBackgroundColor = UIColor(named: "ShellBackground")
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.keyboardDismissMode = .interactive
        // iOS 26 draws a soft « scroll edge effect » (a blur/dim band) at the
        // edges of every scroll view, there to keep system bars legible over
        // scrolled content. RIVER's page draws its own bars and pads its own
        // safe areas, so the band only darkened the bottom (and top) of every
        // page: the page owns its edges.
        for edge in [web.scrollView.topEdgeEffect, web.scrollView.bottomEdgeEffect,
                     web.scrollView.leftEdgeEffect, web.scrollView.rightEdgeEffect] {
            edge.isHidden = true
        }
        web.pageZoom = Self.pageZoom(for: traitCollection.preferredContentSizeCategory)
        #if DEBUG
        web.isInspectable = true
        #endif
        return web
    }

    /// Dynamic Type for the page: the web app is laid out in CSS pixels, so
    /// the whole page scales with the reader's text size (Large = 100 %).
    static func pageZoom(for c: UIContentSizeCategory) -> CGFloat {
        switch c {
        case .extraSmall: return 0.88
        case .small: return 0.92
        case .medium: return 0.96
        case .large: return 1.0
        case .extraLarge: return 1.06
        case .extraExtraLarge: return 1.12
        case .extraExtraExtraLarge: return 1.18
        case .accessibilityMedium: return 1.24
        case .accessibilityLarge: return 1.3
        default: return c.isAccessibilityCategory ? 1.36 : 1.0
        }
    }

    @objc private func textSizeChanged() {
        webView?.pageZoom = Self.pageZoom(for: traitCollection.preferredContentSizeCategory)
    }

    var origin: String? {
        if case .web(let o) = screen { return o }
        return nil
    }

    // MARK: links from widgets, notifications, controls, the quick action

    func follow(_ link: RiverLink) {
        switch link {
        case .changeServer:
            changeServer()
        case .palette:
            guard webView != nil else { pendingLink = link; return }
            bridge?.dispatchLaunch("river:palette")
        case .open(let path):
            guard let web = webView, let o = origin, let url = RiverServer.url(forPath: path, origin: o) else {
                pendingLink = link
                return
            }
            web.load(URLRequest(url: url))
        }
    }

    /// The cold-start target the page asks for once booted (RiverShell.takeLaunchAction).
    func takePendingLaunch() -> String? {
        defer { pendingLink = nil }
        switch pendingLink {
        case .palette: return "river:palette"
        case .open(let path): return path
        default: return nil
        }
    }

    // MARK: the session the widgets read with

    /// Copies the server's cookies where the widget extension can read them
    /// (SharedStore, a shared Keychain group), then redraws the widgets.
    func saveSessionForWidgets(reload: Bool) {
        guard let o = origin, let host = URL(string: o)?.host else { return }
        lastSessionSave = Date()
        WKWebsiteDataStore.default().httpCookieStore.getAllCookies { cookies in
            let mine = cookies.filter { c in
                let d = c.domain.hasPrefix(".") ? String(c.domain.dropFirst()) : c.domain
                return host == d || host.hasSuffix("." + d)
            }
            guard !mine.isEmpty else { return }
            let header = HTTPCookie.requestHeaderFields(with: mine)["Cookie"] ?? ""
            SharedStore.session = .init(cookieHeader: header, savedAt: Date())
            if reload { WidgetCenter.shared.reloadAllTimelines() }
        }
    }

    // MARK: presenting

    func present(safari url: URL) {
        let vc = SFSafariViewController(url: url)
        vc.dismissButtonStyle = .close
        present(vc, animated: true)
    }

    /// Popovers anchor on the bottom centre (iPad, the Duo's inner screen).
    func presentAnchored(_ vc: UIViewController) {
        if let pop = vc.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.maxY - 80, width: 1, height: 1)
            pop.permittedArrowDirections = []
        }
        (presentedViewController ?? self).present(vc, animated: true)
    }
}

// MARK: - navigation

extension ShellViewController: WKNavigationDelegate {

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 preferences: WKWebpagePreferences) async -> (WKNavigationActionPolicy, WKWebpagePreferences) {
        guard let url = action.request.url else { return (.cancel, preferences) }
        if action.shouldPerformDownload { return (.download, preferences) }
        switch url.scheme?.lowercased() {
        case "https", "http":
            if RiverServer.isSameOrigin(url, as: origin) { return (.allow, preferences) }
            // Another site inside the page (a map, a payment frame): allowed in
            // its frame. A link or a redirect of the page itself: Safari's view.
            if action.targetFrame?.isMainFrame == false { return (.allow, preferences) }
            present(safari: url)
            return (.cancel, preferences)
        case "blob", "data", "about":
            return (.allow, preferences)
        default:
            openExternally(url)
            return (.cancel, preferences)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        if let http = response.response as? HTTPURLResponse,
           let disposition = http.value(forHTTPHeaderField: "Content-Disposition"),
           disposition.lowercased().hasPrefix("attachment") {
            return .download
        }
        return response.canShowMIMEType ? .allow : .download
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = bridge?.downloads
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = bridge?.downloads
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        hideCover(animated: true)
        // The session the widgets read with, at most once a minute.
        if Date().timeIntervalSince(lastSessionSave) > 60 { saveSessionForWidgets(reload: false) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let e = error as NSError
        // Cancelled (a new navigation) or handed to a download: not a failure.
        if e.code == NSURLErrorCancelled || (e.domain == "WebKitErrorDomain" && e.code == 102) { return }
        if e.domain == NSURLErrorDomain, let o = origin { showUnreachable(origin: o) }
    }

    /// The page's process was ended by the system (memory): load it again.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        webView.reload()
    }

    /// tel:, mailto:, sms:, maps, WhatsApp… — their apps. `intent:` (an
    /// Android-only link form) falls back to its web address.
    private func openExternally(_ url: URL) {
        var target = url
        if url.scheme == "intent",
           let fallback = url.absoluteString.components(separatedBy: "S.browser_fallback_url=").dropFirst().first?
               .components(separatedBy: ";").first?.removingPercentEncoding,
           let f = URL(string: fallback) {
            target = f
        }
        UIApplication.shared.open(target) { [weak self] ok in
            guard !ok else { return }
            // No WhatsApp on this phone: the same message on wa.me.
            if target.scheme == "whatsapp", let c = URLComponents(url: target, resolvingAgainstBaseURL: false) {
                let phone = c.queryItems?.first(where: { $0.name == "phone" })?.value?.filter(\.isNumber) ?? ""
                var wa = URLComponents(string: "https://wa.me/" + phone)!
                if let text = c.queryItems?.first(where: { $0.name == "text" })?.value {
                    wa.queryItems = [URLQueryItem(name: "text", value: text)]
                }
                if let u = wa.url { self?.present(safari: u) }
            } else if target.scheme == "https" {
                self?.present(safari: target)
            }
        }
    }
}

// MARK: - window.open, alerts, camera

extension ShellViewController: WKUIDelegate {

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        guard let url = action.request.url else { return nil }
        if RiverServer.isSameOrigin(url, as: origin) {
            webView.load(action.request)
        } else if url.scheme == "https" || url.scheme == "http" {
            present(safari: url)
        } else if url.scheme != "about" {
            openExternally(url)
        }
        return nil
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in done.resume() })
            presentAnchored(a)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo) async -> Bool {
        await withCheckedContinuation { done in
            let a = UIAlertController(title: nil, message: message, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in done.resume(returning: false) })
            a.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in done.resume(returning: true) })
            presentAnchored(a)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo) async -> String? {
        await withCheckedContinuation { done in
            let a = UIAlertController(title: nil, message: prompt, preferredStyle: .alert)
            a.addTextField { $0.text = defaultText }
            a.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in done.resume(returning: nil) })
            a.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in
                done.resume(returning: a.textFields?.first?.text ?? "")
            })
            presentAnchored(a)
        }
    }

    /// The camera scanner and voice notes (getUserMedia): the instance's own
    /// page only, and iOS still asks the person the first time.
    func webView(_ webView: WKWebView, decideMediaCapturePermissionsFor origin: WKSecurityOrigin,
                 initiatedBy frame: WKFrameInfo, type: WKMediaCaptureType) async -> WKPermissionDecision {
        guard let mine = self.origin, let o = URL(string: mine) else { return .deny }
        return origin.protocol == o.scheme && origin.host == o.host && origin.port == (o.port ?? 0) ? .prompt : .deny
    }
}

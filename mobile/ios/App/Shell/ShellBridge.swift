import QuickLook
import UIKit
import UserNotifications
import WebKit
import WidgetKit

/// What the RIVER page asks of the phone, the same API the Android app's
/// RiverShellPlugin answers — so the page has ONE code path for both
/// (RIVER's resources/js/lib/nativeShell.js, homeWidgets.js, voicePairing.js).
///
/// The page sees a Capacitor-shaped `window.Capacitor` (platform « ios »,
/// `nativePromise`, `isPluginAvailable`, `PluginHeaders`; see `script`), so
/// `Capacitor.nativePromise('RiverShell', 'saveFile', …)` and @capacitor/core's
/// `registerPlugin('RiverVoicePairing')` both reach this class. Capacitor
/// itself is not in the app.
///
/// Only the chosen instance's own page may call it: a message from another
/// origin (an iframe, a page the shell would never show) is refused.
@MainActor
final class ShellBridge: NSObject, WKScriptMessageHandlerWithReply {

    static let handlerName = "riverShell"

    /// Plugin → methods the page may call.
    static let plugins: [String: [String]] = [
        "RiverShell": ["takeLaunchAction", "setWidgetContext", "changeServer", "refreshWidgets", "saveFile",
                       "shareFiles", "printPdf", "printPage", "notify", "info"],
        "SystemBars": ["setStyle", "show", "hide"],
        "SplashScreen": ["hide", "show"],
        "Haptics": ["impact", "notification", "vibrate", "selectionStart", "selectionChanged", "selectionEnd"],
        "Share": ["share", "canShare"],
        "RiverVoicePairing": ["pair", "status", "unpair"],
    ]

    /// The page's bridge, injected before any of its scripts run.
    static var script: String {
        let headers = plugins.keys.sorted().map { name in
            ["name": name, "methods": plugins[name]!.map { ["name": $0, "rtype": "promise"] }] as [String: Any]
        }
        let json = String(data: try! JSONSerialization.data(withJSONObject: headers), encoding: .utf8)!
        return """
        (function () {
          if (window.Capacitor && window.Capacitor.__riverShell) return;
          var handler = window.webkit.messageHandlers.\(handlerName);
          var headers = \(json);
          var names = headers.map(function (h) { return h.name; });
          // @capacitor/core, if the page bundles it, rebuilds window.Capacitor
          // around this object and keeps nativePromise and PluginHeaders.
          window.CapacitorCustomPlatform = { name: 'ios' };
          window.Capacitor = {
            __riverShell: true,
            PluginHeaders: headers,
            Plugins: {},
            DEBUG: false,
            isLoggingEnabled: false,
            getPlatform: function () { return 'ios'; },
            isNativePlatform: function () { return true; },
            isPluginAvailable: function (n) { return names.indexOf(n) >= 0; },
            convertFileSrc: function (p) { return p; },
            nativeCallback: function () { return Promise.reject(new Error('callbacks are not supported')); },
            nativePromise: function (plugin, method, options) {
              return handler.postMessage({ plugin: String(plugin), method: String(method), options: options || {} })
                .then(function (r) { return r == null ? {} : r; })
                .catch(function (e) { var err = new Error(String(e && e.message || e)); err.code = 'UNAVAILABLE'; throw err; });
            }
          };
        })();
        """
    }

    private weak var shell: ShellViewController?
    let downloads: DownloadController

    init(shell: ShellViewController) {
        self.shell = shell
        downloads = DownloadController(shell: shell)
    }

    // MARK: dispatch

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
        guard let shell, let origin = shell.origin, let o = URL(string: origin),
              message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.protocol == o.scheme,
              message.frameInfo.securityOrigin.host == o.host,
              message.frameInfo.securityOrigin.port == (o.port ?? 0) else {
            replyHandler(nil, "RIVER shell: refused for this page")
            return
        }
        guard let body = message.body as? [String: Any],
              let plugin = body["plugin"] as? String, let method = body["method"] as? String,
              Self.plugins[plugin]?.contains(method) == true else {
            replyHandler(nil, "not implemented on ios")
            return
        }
        let options = body["options"] as? [String: Any] ?? [:]
        Task { @MainActor in
            do {
                let result = try await self.call(plugin, method, options, shell: shell)
                replyHandler(result ?? [:], nil)
            } catch {
                replyHandler(nil, error.localizedDescription)
            }
        }
    }

    struct BridgeError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private func call(_ plugin: String, _ method: String, _ o: [String: Any], shell: ShellViewController) async throws -> [String: Any]? {
        switch (plugin, method) {

        // ------------------------------------------------------- RiverShell
        case ("RiverShell", "takeLaunchAction"):
            return shell.takePendingLaunch().map { ["url": $0] } ?? [:]

        case ("RiverShell", "setWidgetContext"):
            let tiles = (o["quickActions"] as? [[String: Any]] ?? []).map {
                WidgetContext.QuickTile(label: $0["label"] as? String ?? "", url: $0["url"] as? String, icon: $0["icon"] as? String)
            }
            SharedStore.context = WidgetContext(companyId: o["companyId"] as? String ?? "",
                                                locale: o["locale"] as? String ?? "",
                                                quickActions: tiles)
            shell.saveSessionForWidgets(reload: true)
            return nil

        case ("RiverShell", "refreshWidgets"):
            shell.saveSessionForWidgets(reload: true)
            return nil

        case ("RiverShell", "changeServer"):
            DispatchQueue.main.async { shell.changeServer() }
            return nil

        case ("RiverShell", "saveFile"):
            let (name, data) = try Self.file(o, defaultName: "document")
            let url = try DownloadController.store(data, named: name)
            downloads.preview(url)
            return ["uri": url.absoluteString, "filename": url.lastPathComponent]

        case ("RiverShell", "shareFiles"):
            var items: [Any] = []
            for f in o["files"] as? [[String: Any]] ?? [] {
                let (name, data) = try Self.file(f, defaultName: "document")
                items.append(try DownloadController.temporary(data, named: name))
            }
            let text = [o["text"] as? String, o["url"] as? String].compactMap { $0 }.joined(separator: "\n")
            if !text.isEmpty { items.append(text) }
            share(items, subject: o["title"] as? String)
            return nil

        case ("RiverShell", "printPdf"):
            let (name, data) = try Self.file(o, defaultName: "document.pdf")
            let pc = UIPrintInteractionController.shared
            let info = UIPrintInfo.printInfo()
            info.jobName = name
            info.outputType = .general
            pc.printInfo = info
            pc.printingItem = data
            pc.present(animated: true)
            return nil

        case ("RiverShell", "printPage"):
            guard let web = shell.view.subviews.compactMap({ $0 as? WKWebView }).first else { return nil }
            let pc = UIPrintInteractionController.shared
            let info = UIPrintInfo.printInfo()
            info.jobName = o["title"] as? String ?? "RIVER ERP"
            pc.printInfo = info
            pc.printFormatter = web.viewPrintFormatter()
            pc.present(animated: true)
            return nil

        case ("RiverShell", "notify"):
            try await notify(o)
            return nil

        case ("RiverShell", "info"):
            let d = UIDevice.current
            return ["platform": "ios", "system": d.systemVersion, "model": d.model,
                    "idiom": d.userInterfaceIdiom == .pad ? "pad" : "phone",
                    "samsung": false, "dex": false, "stylus": d.userInterfaceIdiom == .pad]

        // ------------------------------------------------------- the rest
        case ("SystemBars", "setStyle"):
            // SystemBars names the PAGE: DARK = a dark page (light icons).
            switch (o["style"] as? String ?? "").uppercased() {
            case "DARK": shell.pageStatusBarStyle = .lightContent
            case "LIGHT": shell.pageStatusBarStyle = .darkContent
            default: shell.pageStatusBarStyle = .default
            }
            return nil
        case ("SystemBars", _):
            return nil

        case ("SplashScreen", "hide"):
            shell.hideCover(animated: true)
            return nil
        case ("SplashScreen", _):
            return nil

        case ("Haptics", "impact"):
            let style: UIImpactFeedbackGenerator.FeedbackStyle =
                ["LIGHT": .light, "HEAVY": .heavy][(o["style"] as? String ?? "").uppercased()] ?? .medium
            UIImpactFeedbackGenerator(style: style).impactOccurred()
            return nil
        case ("Haptics", "notification"):
            let type: UINotificationFeedbackGenerator.FeedbackType =
                ["WARNING": .warning, "ERROR": .error][(o["type"] as? String ?? "").uppercased()] ?? .success
            UINotificationFeedbackGenerator().notificationOccurred(type)
            return nil
        case ("Haptics", "selectionChanged"), ("Haptics", "vibrate"):
            UISelectionFeedbackGenerator().selectionChanged()
            return nil
        case ("Haptics", _):
            return nil

        case ("Share", "canShare"):
            return ["value": true]
        case ("Share", "share"):
            var items: [Any] = []
            if let t = o["text"] as? String { items.append(t) }
            if let u = (o["url"] as? String).flatMap(URL.init(string:)) { items.append(u) }
            for f in o["files"] as? [String] ?? [] { if let u = URL(string: f) { items.append(u) } }
            share(items, subject: o["title"] as? String)
            return ["activityType": ""]

        case ("RiverVoicePairing", "pair"):
            guard let base = o["baseURL"] as? String, let token = o["token"] as? String else {
                throw BridgeError(message: "baseURL and token are required")
            }
            // A token is a credential: HTTPS only, whatever the caller passed.
            guard base.lowercased().hasPrefix("https://") else { throw BridgeError(message: "baseURL must be https") }
            try RiverVoicePairing.save(baseURL: base, token: token)
            return ["paired": true]
        case ("RiverVoicePairing", "status"):
            if let p = try? RiverVoicePairing.load() { return ["paired": true, "baseURL": p.baseURL] }
            return ["paired": false]
        case ("RiverVoicePairing", "unpair"):
            RiverVoicePairing.clear()
            return ["paired": false]

        default:
            throw BridgeError(message: "\(plugin).\(method) is not implemented on ios")
        }
    }

    // MARK: helpers

    /// { filename, mimeType, data (base64) } → a safe name and the bytes.
    private static func file(_ o: [String: Any], defaultName: String) throws -> (String, Data) {
        guard let b64 = o["data"] as? String, let data = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else {
            throw BridgeError(message: "data is required")
        }
        return (DownloadController.safeName(o["filename"] as? String ?? defaultName), data)
    }

    private func share(_ items: [Any], subject: String?) {
        guard let shell, !items.isEmpty else { return }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let subject { vc.setValue(subject, forKey: "subject") }
        shell.presentAnchored(vc)
    }

    /// A server alert that arrived while the app is open → a system
    /// notification; tapping it opens its link (AppDelegate). iOS asks for
    /// permission on the first one.
    private func notify(_ o: [String: Any]) async throws {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        if settings.authorizationStatus == .notDetermined {
            _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
        }
        guard await center.notificationSettings().authorizationStatus == .authorized else {
            throw BridgeError(message: "Notifications are turned off for RIVER ERP")
        }
        let content = UNMutableNotificationContent()
        content.title = o["title"] as? String ?? "RIVER ERP"
        content.body = o["body"] as? String ?? ""
        content.sound = .default
        content.threadIdentifier = "river-alerts"
        if let url = o["url"] as? String { content.userInfo = ["url": url] }
        let id = o["id"] as? String ?? UUID().uuidString
        try await center.add(UNNotificationRequest(identifier: "river.\(id)", content: content, trigger: nil))
    }

    /// `river:launch` on the page (lib/homeWidgets.js installLaunchActions).
    func dispatchLaunch(_ url: String) {
        guard let web = shell?.view.subviews.compactMap({ $0 as? WKWebView }).first,
              let json = String(data: try! JSONSerialization.data(withJSONObject: [url]), encoding: .utf8) else { return }
        web.evaluateJavaScript("(function(u){var e=new Event('river:launch');e.url=u;window.dispatchEvent(e);})(\(json)[0])")
    }
}

// MARK: - downloads

/// Files the page builds or the server sends as attachments land in the
/// app's Documents (Files › On My iPhone › RIVER ERP), and open in Quick
/// Look — share, print, save elsewhere from there.
@MainActor
final class DownloadController: NSObject, WKDownloadDelegate, QLPreviewControllerDataSource {

    private weak var shell: ShellViewController?
    private var previewURL: URL?
    private var pending: [ObjectIdentifier: URL] = [:]

    init(shell: ShellViewController) { self.shell = shell }

    static func safeName(_ name: String) -> String {
        let bad = CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)
        let n = name.components(separatedBy: bad).joined(separator: "_").trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "document" : n
    }

    private static var downloads: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// A name that does not overwrite: « facture.pdf », « facture (2).pdf »…
    static func uniqueURL(_ name: String) -> URL {
        let dir = downloads
        var url = dir.appendingPathComponent(name)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = dir.appendingPathComponent("\(base) (\(n))" + (ext.isEmpty ? "" : ".\(ext)"))
            n += 1
        }
        return url
    }

    static func store(_ data: Data, named name: String) throws -> URL {
        let url = uniqueURL(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func temporary(_ data: Data, named name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shared", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: url)
        try data.write(to: url, options: .atomic)
        return url
    }

    func preview(_ url: URL) {
        previewURL = url
        let ql = QLPreviewController()
        ql.dataSource = self
        shell?.presentAnchored(ql)
    }

    nonisolated func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    nonisolated func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
        MainActor.assumeIsolated { (previewURL ?? URL(fileURLWithPath: "/")) as NSURL }
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String) async -> URL? {
        let url = Self.uniqueURL(Self.safeName(suggestedFilename))
        pending[ObjectIdentifier(download)] = url
        return url
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let url = pending.removeValue(forKey: ObjectIdentifier(download)) { preview(url) }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        pending.removeValue(forKey: ObjectIdentifier(download))
    }
}

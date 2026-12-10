import UIKit
import WidgetKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {

    var window: UIWindow?
    private var shell: ShellViewController? { window?.rootViewController as? ShellViewController }

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        // A link the app was cold-started with: the widget block, the tile,
        // the notification or the quick action that opened it.
        var first: RiverLink? = options.urlContexts.first.flatMap { RiverLink(url: $0.url) }
        if let item = options.shortcutItem { first = Self.link(for: item) }
        window.rootViewController = ShellViewController(initialLink: first ?? RiverInbox.take())
        window.tintColor = UIColor(named: "AccentColor")
        self.window = window
        window.makeKeyAndVisible()

        NotificationCenter.default.addObserver(forName: RiverInbox.notification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.takeInbox() }
        }
    }

    func scene(_ scene: UIScene, openURLContexts contexts: Set<UIOpenURLContext>) {
        guard let link = contexts.first.flatMap({ RiverLink(url: $0.url) }) else { return }
        shell?.follow(link)
    }

    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
                     completionHandler: @escaping (Bool) -> Void) {
        guard let link = Self.link(for: shortcutItem) else { completionHandler(false); return }
        shell?.follow(link)
        completionHandler(true)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        takeInbox()
    }

    /// Leaving the app: the widgets read with the session it has now.
    func sceneDidEnterBackground(_ scene: UIScene) {
        shell?.saveSessionForWidgets(reload: true)
    }

    private func takeInbox() {
        if let link = RiverInbox.take() { shell?.follow(link) }
    }

    /// Info.plist UIApplicationShortcutItems: « Changer de serveur » on a
    /// long-press of the Home Screen icon (as on Android).
    private static func link(for item: UIApplicationShortcutItem) -> RiverLink? {
        item.type == "ma.river.erp.change-server" ? .changeServer : nil
    }
}

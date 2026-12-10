import UIKit
import UserNotifications

/// RIVER ERP for iPhone and iPad: a native shell around the RIVER web app
/// the browser gets (one codebase), plus what a web page cannot do alone —
/// Home Screen and Lock Screen widgets, Control Center, Siri, notifications,
/// downloads, sharing, printing. The Android twin is mobile/android.
///
/// UIKit owns the window (ShellViewController) so the status bar can follow
/// the PAGE's light/dark, which may differ from the system's; every screen
/// the app draws itself is SwiftUI.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: "Default", sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }

    // MARK: notifications (RiverShell.notify — a server alert while the app is open)

    /// Shown as a banner even with the app in front: the page's own bell
    /// shows it too, but the banner is what reaches a watch and the Lock Screen.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    /// A tapped alert opens its link (same instance only).
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let target = response.notification.request.content.userInfo["url"] as? String,
              let link = RiverLink.from(target: target) else { return }
        await MainActor.run { RiverInbox.post(link) }
    }
}

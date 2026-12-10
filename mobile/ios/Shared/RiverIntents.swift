import AppIntents
import WidgetKit

/// Where a widget button, a Control Center control or Shortcuts asked the
/// app to go. The intent may run in the widget extension or in the app;
/// either way the target is left here and the app takes it when it comes
/// forward (SceneDelegate → ShellViewController.follow).
enum RiverInbox {
    static let notification = Notification.Name("ma.river.erp.launch")

    static func post(_ link: RiverLink) {
        SharedStore.set(link.url.absoluteString.data(using: .utf8), for: "inbox")
        NotificationCenter.default.post(name: notification, object: nil)
    }

    static func take() -> RiverLink? {
        guard let s = SharedStore.data("inbox").flatMap({ String(data: $0, encoding: .utf8) }),
              let url = URL(string: s) else { return nil }
        SharedStore.set(nil, for: "inbox")
        return RiverLink(url: url)
    }
}

/// « Rechercher dans RIVER » — the page's search palette (⌘K): pages,
/// documents, contacts, actions. Control Center, the Action button, the Lock
/// Screen and Shortcuts.
struct OpenRiverSearchIntent: AppIntent {
    static let title: LocalizedStringResource = "Search RIVER"
    static let description = IntentDescription("Opens RIVER ERP on its search: pages, documents, contacts and actions.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    func perform() async throws -> some IntentResult {
        RiverInbox.post(.palette)
        return .result()
    }
}

/// Opens RIVER ERP where it was.
struct OpenRiverIntent: AppIntent {
    static let title: LocalizedStringResource = "Open RIVER ERP"
    static let supportedModes: IntentModes = .foreground(.immediate)

    func perform() async throws -> some IntentResult { .result() }
}

/// The ↻ on a widget: every RIVER widget reads its figures again.
struct RefreshRiverWidgetsIntent: AppIntent {
    static let title: LocalizedStringResource = "Refresh RIVER widgets"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

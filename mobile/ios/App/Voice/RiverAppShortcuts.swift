import AppIntents

/// The phrases Siri will listen for.
///
/// TYPECHECKED, NOT YET BUILT FOR iOS: checked 2026-11-19 against Apple's
/// 27.2 SDK (App Intents, Swift 5 and 6) by scripts/ios-typecheck.sh.
/// The first Xcode build on a device is still the first real run.
///
/// Three rules from Apple's documentation drive the shape of this file,
/// and breaking any of them makes the phrases silently not work:
///
///  1. EVERY phrase must contain `\(.applicationName)`. A phrase without it
///     is dropped. The app name token resolves to the bundle's display name
///     ("RIVER ERP") and to any alternative names listed in
///     `INAlternativeAppNames` in Info.plist — which is how "RIVER" alone
///     can work as well.
///
///  2. Phrases are NOT localised by translating this file. They come from
///     `AppShortcuts.strings`, keyed by the English phrase written here.
///     A French speaker says a French phrase only because fr.lproj ships
///     one. The team reads French, English and Arabic, so all three ship.
///
///  3. The system takes at most TEN App Shortcuts per app, and shows the
///     first few on the Shortcuts tile. The order below is the order they
///     matter in from a car.
///
/// Note the two CREATE entries. `CreateRiverDocumentIntent` takes one
/// free-text sentence and is what a driver uses — « nouveau devis dans
/// RIVER », then the whole sentence in one breath. `CreateQuoteIntent`
/// and `CreateInvoiceIntent` take a resolved customer and let Siri ask
/// « lequel ? »; they are reachable by phrase too, and they are what the
/// Shortcuts editor exposes to anyone building an automation.
@available(iOS 16.0, *)
struct RiverAppShortcuts: AppShortcutsProvider {

    /// Shown on the Shortcuts tile; nothing functional depends on it.
    static let shortcutTileColor: ShortcutTileColor = .navy

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CreateRiverDocumentIntent(),
            phrases: [
                "Create a document in \(.applicationName)",
                "New quote in \(.applicationName)",
                "New invoice in \(.applicationName)",
                "Bill with \(.applicationName)",
            ],
            shortTitle: "New quote or invoice",
            systemImageName: "doc.badge.plus"
        )

        AppShortcut(
            intent: AskRiverIntent(),
            phrases: [
                "Ask \(.applicationName)",
                "Ask \(.applicationName) a question",
            ],
            shortTitle: "Ask a question",
            systemImageName: "bubble.left.and.bubble.right"
        )

        AppShortcut(
            intent: LastRiverDocumentIntent(),
            phrases: [
                "Last document number in \(.applicationName)",
                "Give me the number from \(.applicationName)",
            ],
            shortTitle: "Last document number",
            systemImageName: "number"
        )

        AppShortcut(
            intent: RiverInvoiceStatusIntent(),
            phrases: [
                "Invoice status in \(.applicationName)",
                "Check an invoice in \(.applicationName)",
            ],
            shortTitle: "Where an invoice stands",
            systemImageName: "checkmark.circle"
        )

        AppShortcut(
            intent: CreateQuoteIntent(),
            phrases: [
                "Quote a customer in \(.applicationName)",
            ],
            shortTitle: "Quote a customer",
            systemImageName: "doc.text"
        )

        AppShortcut(
            intent: CreateInvoiceIntent(),
            phrases: [
                "Invoice a customer in \(.applicationName)",
            ],
            shortTitle: "Invoice a customer",
            systemImageName: "doc.text.fill"
        )

        AppShortcut(
            intent: OpenRiverSearchIntent(),
            phrases: [
                "Search in \(.applicationName)",
                "Open \(.applicationName) search",
            ],
            shortTitle: "Search RIVER",
            systemImageName: "magnifyingglass"
        )

        AppShortcut(
            intent: RiverSelfTestIntent(),
            phrases: [
                "Is \(.applicationName) connected",
                "Check \(.applicationName) connection",
            ],
            shortTitle: "Is RIVER connected",
            systemImageName: "antenna.radiowaves.left.and.right"
        )
    }
}

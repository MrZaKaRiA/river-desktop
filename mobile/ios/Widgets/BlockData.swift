import AppIntents
import WidgetKit

// MARK: - the blocks a person may pick

/// A block of the server's catalogue (GET /api/mobile/home-widgets): only
/// what THIS person may see is offered — nothing is listed from the app.
struct RiverBlockEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "RIVER block"
    static let defaultQuery = RiverBlockQuery()

    var id: String
    var title: String
    var detail: String?

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)", subtitle: detail.map { "\($0)" },
                              image: .init(systemName: BlockStyle.symbol(for: id)))
    }
}

struct RiverBlockQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [RiverBlockEntity] {
        let all = await Self.catalogue()
        return identifiers.map { id in
            all.first { $0.id == id } ?? RiverBlockEntity(id: id, title: SharedStore.snapshot(id)?.title ?? id)
        }
    }

    func suggestedEntities() async throws -> [RiverBlockEntity] {
        await Self.catalogue()
    }

    /// Read now; the last list when offline.
    static func catalogue() async -> [RiverBlockEntity] {
        let list: [CatalogEntry]
        switch await RiverAPI.catalog() {
        case .success(let l): list = l
        case .failure: list = SharedStore.catalog ?? []
        }
        return list.filter(\.available).map { RiverBlockEntity(id: $0.key, title: $0.title, detail: $0.description) }
    }
}

/// « Modifier le widget »: which blocks, in which order.
struct RiverBlocksIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose blocks"
    static let description = IntentDescription("Tick one or more blocks — they show in the order you tick them.")

    @Parameter(title: "Blocks", size: [
        .systemSmall: 1, .systemMedium: 2, .systemLarge: 4, .systemExtraLarge: 4,
        .accessoryRectangular: 1, .accessoryCircular: 1, .accessoryInline: 1,
    ])
    var blocks: [RiverBlockEntity]?

    init() {}
}

// MARK: - reading

/// Why the figures are not fresh, worst first.
enum BlockNote: Int, Comparable {
    case offline = 1, signedOut, outdated, noServer, refused, chooseBlocks

    static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }

    init(_ f: RiverAPI.Failure) {
        switch f {
        case .offline: self = .offline
        case .signedOut, .noSession: self = .signedOut
        case .outdated: self = .outdated
        case .noServer: self = .noServer
        case .refused: self = .refused
        }
    }

    var text: LocalizedStringResource {
        switch self {
        case .offline: "Offline — last figures shown."
        case .signedOut: "Session ended — open RIVER ERP to sign in again."
        case .outdated: "Your RIVER server does not offer widgets yet — update it to the latest version."
        case .noServer: "Open RIVER ERP and sign in to use this widget."
        case .refused: "Not available for your role."
        case .chooseBlocks: "Touch and hold, then Edit Widget to choose its blocks."
        }
    }
}

struct BlocksEntry: TimelineEntry {
    var date: Date
    var blocks: [WidgetSnapshot]
    var note: BlockNote?
    /// The redacted gallery placeholder.
    var placeholder = false
}

enum BlockLoader {
    /// Every chosen block read now; a block that cannot be read falls back
    /// to its last copy, and the worst reason is noted under the figures.
    static func entry(keys: [String]) async -> BlocksEntry {
        guard !keys.isEmpty else { return BlocksEntry(date: .now, blocks: [], note: .chooseBlocks) }
        guard SharedStore.server != nil else { return BlocksEntry(date: .now, blocks: [], note: .noServer) }
        var blocks: [WidgetSnapshot] = []
        var note: BlockNote?
        var refused = false
        for key in keys {
            switch await RiverAPI.snapshot(key) {
            case .success(let s):
                blocks.append(s)
            case .failure(.refused):
                refused = true
            case .failure(let f):
                if let old = SharedStore.snapshot(key) { blocks.append(old) }
                let n = BlockNote(f)
                if note == nil || n > note! { note = n }
            }
        }
        if blocks.isEmpty, note == nil, refused { note = .refused }
        return BlocksEntry(date: .now, blocks: blocks, note: note)
    }

    /// The last copies, no network (the gallery, a placed widget's first draw).
    static func cached(keys: [String]) -> BlocksEntry {
        let blocks = keys.compactMap(SharedStore.snapshot)
        return blocks.isEmpty ? placeholder(keys: keys) : BlocksEntry(date: .now, blocks: blocks, note: nil)
    }

    /// A shape to redact while loading: no figure is invented — it is drawn
    /// with `.redacted(reason: .placeholder)`.
    static func placeholder(keys: [String]) -> BlocksEntry {
        let shape = WidgetSnapshot(key: keys.first ?? "treasury", title: "RIVER ERP", value: "000 000", caption: "000000000000",
                                   lines: Array(repeating: .init(label: "000000000000", value: "00 000", tone: nil), count: 3),
                                   chart: nil, link: nil)
        return BlocksEntry(date: .now, blocks: [shape], note: nil, placeholder: true)
    }

    /// Every 30 minutes, as on Android; also when the app leaves the
    /// foreground and with the ↻ button.
    static func timeline(_ entry: BlocksEntry) -> Timeline<BlocksEntry> {
        Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(30 * 60)))
    }
}

// MARK: - providers

/// The « RIVER » widget: the blocks chosen in Edit Widget.
struct ChosenBlocksProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> BlocksEntry { BlockLoader.placeholder(keys: []) }

    func snapshot(for config: RiverBlocksIntent, in context: Context) async -> BlocksEntry {
        if context.isPreview {
            return BlockLoader.cached(keys: Self.keys(config, context.family, catalogue: SharedStore.catalog ?? []))
        }
        return await BlockLoader.entry(keys: await Self.keys(config, context.family))
    }

    func timeline(for config: RiverBlocksIntent, in context: Context) async -> Timeline<BlocksEntry> {
        BlockLoader.timeline(await BlockLoader.entry(keys: await Self.keys(config, context.family)))
    }

    /// The blocks chosen in Edit Widget; before any choice, the first ones of
    /// the server's own catalogue for this person (its order, its role
    /// filter), as many as the size holds — a new widget is never empty.
    static func keys(_ config: RiverBlocksIntent, _ family: WidgetFamily) async -> [String] {
        if let chosen = config.blocks, !chosen.isEmpty { return chosen.map(\.id) }
        let list: [CatalogEntry]
        switch await RiverAPI.catalog() {
        case .success(let l): list = l
        case .failure: list = SharedStore.catalog ?? []
        }
        return keys(config, family, catalogue: list)
    }

    static func keys(_ config: RiverBlocksIntent, _ family: WidgetFamily, catalogue: [CatalogEntry]) -> [String] {
        if let chosen = config.blocks, !chosen.isEmpty { return chosen.map(\.id) }
        let room: Int = switch family {
        case .systemMedium: 2
        case .systemLarge, .systemExtraLarge: 4
        default: 1
        }
        return catalogue.filter(\.available).prefix(room).map(\.key)
    }

    func recommendations() -> [AppIntentRecommendation<RiverBlocksIntent>] { [] }
}

/// A ready-made widget: its blocks are fixed (Android's HomeWidgets.PRESETS).
struct PresetBlocksProvider: TimelineProvider {
    let keys: [String]

    func placeholder(in context: Context) -> BlocksEntry { BlockLoader.placeholder(keys: keys) }

    func getSnapshot(in context: Context, completion: @escaping (BlocksEntry) -> Void) {
        if context.isPreview { completion(BlockLoader.cached(keys: keys)); return }
        Task { completion(await BlockLoader.entry(keys: keys)) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BlocksEntry>) -> Void) {
        Task { completion(BlockLoader.timeline(await BlockLoader.entry(keys: keys))) }
    }
}

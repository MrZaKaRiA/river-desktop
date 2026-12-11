import AppIntents
import SwiftUI
import WidgetKit

@main
struct RiverWidgetsBundle: WidgetBundle {
    var body: some Widget {
        RiverBlocksWidget()
        RiverAgendaWidget()
        RiverTasksWidget()
        RiverDueWidget()
        RiverRevenueWidget()
        RiverTreasuryWidget()
        RiverQuickActionsWidget()
        RiverSearchWidget()
        RiverSearchControl()
    }
}

private let blockFamilies: [WidgetFamily] = [
    .systemSmall, .systemMedium, .systemLarge, .systemExtraLarge,
    .accessoryRectangular, .accessoryCircular, .accessoryInline,
]

/// « RIVER »: the blocks of your choice, with charts (Edit Widget).
struct RiverBlocksWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "ma.river.erp.blocks", intent: RiverBlocksIntent.self, provider: ChosenBlocksProvider()) {
            BlocksWidgetView(entry: $0)
        }
        .configurationDisplayName("RIVER")
        .description("Your choice of RIVER blocks, with charts: cash, monthly revenue, 30-day income, unpaid invoices, tasks…")
        .supportedFamilies(blockFamilies)
    }
}

/// The ready-made widgets: their blocks are fixed (Android's HomeWidgets.PRESETS).
private func preset(_ kind: String, _ keys: [String], _ name: LocalizedStringResource,
                    _ detail: LocalizedStringResource) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: PresetBlocksProvider(keys: keys)) {
        BlocksWidgetView(entry: $0)
    }
    .configurationDisplayName(name)
    .description(detail)
    .supportedFamilies(blockFamilies)
}

struct RiverAgendaWidget: Widget {
    var body: some WidgetConfiguration {
        preset("ma.river.erp.agenda", ["agenda"], "RIVER · Agenda",
               "The next 7 days from your RIVER planning: tasks, projects, due dates, absences, cheques.")
    }
}

struct RiverTasksWidget: Widget {
    var body: some WidgetConfiguration {
        preset("ma.river.erp.tasks", ["my_tasks"], "RIVER · Tasks", "Your open tasks, the late ones first.")
    }
}

struct RiverDueWidget: Widget {
    var body: some WidgetConfiguration {
        preset("ma.river.erp.due", ["upcoming_due"], "RIVER · Due dates", "Invoices to collect and quotes about to expire.")
    }
}

struct RiverRevenueWidget: Widget {
    var body: some WidgetConfiguration {
        preset("ma.river.erp.revenue", ["revenue_month", "income_trend"], "RIVER · Revenue",
               "This month’s revenue and the last 30 days, with charts.")
    }
}

struct RiverTreasuryWidget: Widget {
    var body: some WidgetConfiguration {
        preset("ma.river.erp.treasury", ["treasury"], "RIVER · Cash",
               "Your consolidated bank and cash balance, with its daily chart.")
    }
}

// MARK: - quick actions

struct ActionsEntry: TimelineEntry {
    var date: Date
    var tiles: [WidgetContext.QuickTile]
}

struct ActionsProvider: TimelineProvider {
    func placeholder(in context: Context) -> ActionsEntry { ActionsEntry(date: .now, tiles: SharedStore.context?.quickActions ?? []) }
    func getSnapshot(in context: Context, completion: @escaping (ActionsEntry) -> Void) {
        completion(ActionsEntry(date: .now, tiles: SharedStore.context?.quickActions ?? []))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ActionsEntry>) -> Void) {
        // The page pushes new tiles (setWidgetContext) and reloads the widgets
        // itself; an hourly re-read also catches tiles saved while it was off.
        completion(Timeline(entries: [ActionsEntry(date: .now, tiles: SharedStore.context?.quickActions ?? [])],
                            policy: .after(.now.addingTimeInterval(3600))))
    }
}

/// « Actions rapides »: the dashboard's Quick actions tiles of the person
/// signed in (the page computes them from its own rights).
struct RiverQuickActionsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ma.river.erp.actions", provider: ActionsProvider()) { QuickActionsView(entry: $0) }
            .configurationDisplayName("RIVER quick actions")
            .description("Your RIVER shortcuts: new invoice, new quote, expense, search…")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct QuickActionsView: View {
    let entry: ActionsEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    private var slots: Int { family == .systemSmall ? 4 : 8 }
    private var columns: Int { family == .systemMedium ? 4 : 2 }

    var body: some View {
        Group {
            if entry.tiles.isEmpty {
                // Nothing from the page yet: the search is open to everyone
                // (the web's quickActionTiles always has it), so it works now;
                // the person's own tiles arrive with the next page load.
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Wordmark(layout: .inline, height: 13)
                        Spacer(minLength: 0)
                    }
                    Link(destination: RiverLink.palette.url) {
                        Label("Search RIVER", systemImage: "magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(mode == .fullColor ? Color("Ink") : Color.primary)
                            .widgetAccentable()
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(mode == .fullColor ? AnyShapeStyle(Color("Tile")) : AnyShapeStyle(.fill.quaternary),
                                        in: .rect(cornerRadius: 14, style: .continuous))
                    }
                    Spacer(minLength: 0)
                    Text(SharedStore.server == nil ? "Open RIVER ERP and sign in to load your shortcuts."
                                                   : "Your shortcuts appear once RIVER ERP has loaded your dashboard.")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                let tiles = Array(entry.tiles.prefix(slots))
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    ForEach(Array(stride(from: 0, to: tiles.count, by: columns)), id: \.self) { start in
                        GridRow {
                            ForEach(tiles[start..<min(start + columns, tiles.count)]) { tile($0) }
                            if start + columns > tiles.count {
                                ForEach(0..<(start + columns - tiles.count), id: \.self) { _ in Color.clear.gridCellUnsizedAxes([.horizontal, .vertical]) }
                            }
                        }
                    }
                }
            }
        }
        .containerBackground(for: .widget) { Color("Surface") }
        .widgetURL(RiverLink.open(path: "/").url)
    }

    @ViewBuilder private func tile(_ t: WidgetContext.QuickTile) -> some View {
        // One label size for every tile (a per-label scale factor made
        // « New quote » larger than « Add expense »): long labels wrap.
        let content = VStack(spacing: 4) {
            if let data = t.iconData, let img = UIImage(data: data) {
                Image(uiImage: img.withRenderingMode(.alwaysTemplate))
                    .resizable().scaledToFit()
                    .frame(width: 20, height: 20)
                    .widgetAccentable()
            }
            Text(t.label)
                .font(.caption2.weight(.medium))
                .lineLimit(2)
                .allowsTightening(true)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(mode == .fullColor ? Color("Ink") : Color.primary)
        .padding(6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(mode == .fullColor ? AnyShapeStyle(Color("Tile")) : AnyShapeStyle(.fill.quaternary),
                    in: .rect(cornerRadius: 14, style: .continuous))

        if let link = RiverLink.from(target: t.url) {
            Link(destination: link.url) { content }
        } else {
            content
        }
    }
}

// MARK: - search (Lock Screen, Control Center, Action button)

struct RiverSearchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ma.river.erp.search", provider: StaticDateProvider()) { _ in
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "magnifyingglass").font(.title2.weight(.semibold)).widgetAccentable()
            }
            .accessibilityLabel(Text("Search RIVER"))
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(RiverLink.palette.url)
        }
        .configurationDisplayName("Search RIVER")
        .description("Opens RIVER ERP on its search: pages, documents, contacts and actions.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct StaticDateProvider: TimelineProvider {
    struct Entry: TimelineEntry { var date: Date }
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}

struct RiverSearchControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ma.river.erp.control.search") {
            ControlWidgetButton(action: OpenRiverSearchIntent()) {
                Label("Search RIVER", systemImage: "magnifyingglass")
            }
        }
        .displayName("Search RIVER")
        .description("Opens RIVER ERP on its search: pages, documents, contacts and actions.")
    }
}

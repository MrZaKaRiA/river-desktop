import Charts
import SwiftUI
import WidgetKit

/// How a block looks: its symbol and its tones, in every rendering mode —
/// full colour, tinted / clear Home Screen (accented) and the Lock Screen
/// (vibrant), light and dark.
enum BlockStyle {
    /// SF Symbol per block key (the Android app draws none; iOS lists them in
    /// Edit Widget and on the Lock Screen). An unknown key gets a neutral one.
    static func symbol(for key: String) -> String {
        switch key {
        case "treasury": "banknote"
        case "today_sales": "cart"
        case "unpaid_invoices": "doc.text"
        case "revenue_month": "chart.bar"
        case "my_tasks": "checklist"
        case "approvals": "checkmark.seal"
        case "upcoming_due": "calendar.badge.clock"
        case "stock_alerts": "shippingbox"
        case "cheques_due": "signature"
        case "shipments_today": "truck.box"
        case "income_trend": "chart.line.uptrend.xyaxis"
        case "expenses_by_category": "chart.pie"
        case "top_customers": "person.2"
        case "agenda": "calendar"
        default: "square.grid.2x2"
        }
    }
}

struct ToneColor {
    let mode: WidgetRenderingMode

    func callAsFunction(_ tone: String?) -> Color {
        guard mode == .fullColor else { return .primary }
        switch tone {
        case "danger": return Color("Danger")
        case "warning": return Color("Warning")
        case "success": return Color("Success")
        default: return Color("Ink")
        }
    }
}

// MARK: - one block

struct BlockHeader: View {
    let block: WidgetSnapshot
    var body: some View {
        Label {
            Text(block.title).lineLimit(1)
        } icon: {
            Image(systemName: BlockStyle.symbol(for: block.key))
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .labelStyle(.titleAndIcon)
    }
}

struct BlockValue: View {
    let block: WidgetSnapshot
    var size: Font = .title2
    var body: some View {
        if let v = block.value, !v.isEmpty {
            // A whole amount with its currency, never « 2.589.922,99 M… »:
            // the largest size that fits (scale factors alone are ignored
            // next to a numeric content transition).
            ViewThatFits(in: .horizontal) {
                ForEach(Self.steps(from: size), id: \.self) { f in
                    Text(v).font(f.weight(.bold)).monospacedDigit().lineLimit(1).fixedSize()
                }
                Text(v).font(.caption.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
            }
            .contentTransition(.numericText())
            .widgetAccentable()
        }
    }

    private static func steps(from size: Font) -> [Font] {
        let ladder: [Font] = [.largeTitle, .title, .title2, .title3, .headline, .subheadline, .footnote]
        guard let i = ladder.firstIndex(of: size) else { return [size, .headline, .subheadline, .footnote] }
        return Array(ladder[i...])
    }
}

struct BlockLines: View {
    let block: WidgetSnapshot
    var max: Int
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let tone = ToneColor(mode: mode)
        VStack(spacing: 4) {
            ForEach(Array(block.lines.prefix(max).enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(line.label).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 4)
                    if let v = line.value, !v.isEmpty {
                        Text(v).monospacedDigit().foregroundStyle(tone(line.tone)).lineLimit(1).layoutPriority(1)
                    }
                }
                .font(.caption)
            }
        }
    }
}

/// The source's own series: bars (signed: green up, red down) or a filled line.
struct BlockChart: View {
    let chart: WidgetSnapshot.Chart
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        let tone = ToneColor(mode: mode)
        let pts = Array(chart.points.enumerated())
        VStack(spacing: 2) {
            Chart(pts, id: \.offset) { i, p in
                if chart.kind == "line" {
                    AreaMark(x: .value("i", i), y: .value("v", p.value))
                        .foregroundStyle(tone(nil).opacity(0.12))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("i", i), y: .value("v", p.value))
                        .foregroundStyle(tone(nil))
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.monotone)
                } else {
                    BarMark(x: .value("i", i), y: .value("v", p.value))
                        .foregroundStyle(chart.signed ? tone(p.value >= 0 ? "success" : "danger") : tone(nil).opacity(0.8))
                        .clipShape(.rect(cornerRadius: 2))
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .widgetAccentable()
            .accessibilityHidden(true)

            if chart.axis, let first = chart.points.first?.label, let last = chart.points.last?.label {
                HStack {
                    Text(first)
                    Spacer()
                    if last != first { Text(last) }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }
}

/// How much of a block a layout shows. WidgetKit cannot scroll, so every
/// family tries these from the richest down and keeps the first that fits
/// (`ViewThatFits`): the top of each block — title and figure — always shows,
/// detail is what gives way.
struct Density: Hashable {
    var lines: Int
    var chart: CGFloat
    var caption = true

    /// From the richest to the barest, for a block given `room` lines at most.
    static func ladder(lines room: Int, chart: CGFloat) -> [Density] {
        var out: [Density] = []
        var l = room
        while l >= 1 {
            out.append(Density(lines: l, chart: chart))
            l -= l > 3 ? 2 : 1
        }
        out.append(Density(lines: 1, chart: chart * 0.6))
        out.append(Density(lines: 1, chart: 0))
        out.append(Density(lines: 0, chart: 0))
        out.append(Density(lines: 0, chart: 0, caption: false))
        return out
    }
}

/// A block as a section: title, figure, caption, chart and lines.
struct BlockSection: View {
    let block: WidgetSnapshot
    var density: Density

    init(block: WidgetSnapshot, density: Density) {
        self.block = block
        self.density = density
    }

    init(block: WidgetSnapshot, lines: Int, chartHeight: CGFloat = 48) {
        self.init(block: block, density: Density(lines: lines, chart: chartHeight))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            BlockHeader(block: block)
            BlockValue(block: block)
            if density.caption, let c = block.caption, !c.isEmpty {
                Text(c).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            if density.chart > 0, let chart = block.chart, !chart.points.isEmpty {
                BlockChart(chart: chart).frame(height: density.chart)
            }
            if density.lines > 0 && !block.lines.isEmpty {
                // With a chart above, three lines at most: the chart says the rest.
                BlockLines(block: block, max: block.chart == nil || density.chart == 0 ? density.lines : min(density.lines, 3))
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .combine)
    }
}

/// A tap on a block opens its page.
struct BlockLink<Content: View>: View {
    let block: WidgetSnapshot
    @ViewBuilder var content: Content
    var body: some View {
        if let link = RiverLink.from(target: block.link) {
            Link(destination: link.url) { content }
        } else {
            content
        }
    }
}

// MARK: - the widget

struct BlocksWidgetView: View {
    let entry: BlocksEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode

    var body: some View {
        Group {
            switch family {
            case .accessoryInline: inline
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            default: home
            }
        }
        .redacted(reason: entry.placeholder ? .placeholder : [])
        .containerBackground(for: .widget) { Color("Surface") }
        .widgetURL(entry.blocks.first.flatMap { RiverLink.from(target: $0.link) }?.url ?? RiverLink.open(path: "/").url)
    }

    // Home Screen and Today View, every size (the Duo's inner screen and the
    // iPad get the large and extra-large ones, which show the most).
    @ViewBuilder private var home: some View {
        if entry.blocks.isEmpty {
            message(entry.note ?? .chooseBlocks)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                fitted
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
                if family != .systemSmall { footer }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// The richest layout of the family that fits its height.
    @ViewBuilder private var fitted: some View {
        let blocks = entry.blocks
        switch family {
        case .systemSmall:
            smallBlock(blocks[0])
        case .systemMedium:
            if blocks.count == 1 {
                mediumSingle(blocks[0])
            } else {
                ladder(lines: 3, chart: 34) { grid(Array(blocks.prefix(2)), columns: 2, density: $0) }
            }
        case .systemLarge:
            if blocks.count == 1 {
                ladder(lines: 7, chart: 96) { d in BlockLink(block: blocks[0]) { BlockSection(block: blocks[0], density: d) } }
            } else if blocks.count == 4 {
                ladder(lines: 4, chart: 40) { grid(blocks, columns: 2, density: $0) }
            } else {
                ladder(lines: blocks.count > 2 ? 4 : 6, chart: 40) { stack(Array(blocks.prefix(3)), density: $0) }
            }
        default: // systemExtraLarge (iPad, Duo open): everything side by side
            ladder(lines: 7, chart: 72) { grid(Array(blocks.prefix(4)), columns: blocks.count == 1 ? 1 : 2, density: $0) }
        }
    }

    /// Tries `make` from the richest density down; WidgetKit draws the first that fits.
    private func ladder<V: View>(lines: Int, chart: CGFloat, @ViewBuilder _ make: @escaping (Density) -> V) -> some View {
        ViewThatFits(in: .vertical) {
            ForEach(Density.ladder(lines: lines, chart: chart), id: \.self) { make($0) }
        }
    }

    private func smallBlock(_ b: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            BlockHeader(block: b)
            Spacer(minLength: 0)
            BlockValue(block: b, size: .title)
            if let c = b.caption, !c.isEmpty {
                Text(c).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
            if let chart = b.chart, !chart.points.isEmpty {
                BlockChart(chart: WidgetSnapshot.Chart(kind: chart.kind, signed: chart.signed, axis: false, points: chart.points))
                    .frame(height: 30)
            } else if let line = b.lines.first {
                Text("\(line.label) · \(line.value ?? "")").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            } else if let note = entry.note {
                Text(note.text).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func mediumSingle(_ b: WidgetSnapshot) -> some View {
        BlockLink(block: b) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    BlockHeader(block: b)
                    BlockValue(block: b)
                    if let c = b.caption, !c.isEmpty {
                        Text(c).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let chart = b.chart, !chart.points.isEmpty { BlockChart(chart: chart).frame(maxHeight: 44) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !b.lines.isEmpty {
                    ViewThatFits(in: .vertical) {
                        ForEach([5, 4, 3, 2, 1], id: \.self) { BlockLines(block: b, max: $0) }
                    }
                    .frame(maxWidth: .infinity, alignment: .top)
                }
            }
        }
    }

    private func grid(_ blocks: [WidgetSnapshot], columns: Int, density: Density) -> some View {
        Grid(horizontalSpacing: 14, verticalSpacing: 10) {
            ForEach(Array(stride(from: 0, to: blocks.count, by: columns)), id: \.self) { start in
                GridRow(alignment: .top) {
                    ForEach(blocks[start..<min(start + columns, blocks.count)]) { b in
                        BlockLink(block: b) { BlockSection(block: b, density: density) }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func stack(_ blocks: [WidgetSnapshot], density: Density) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { i, b in
                if i > 0 { Divider() }
                BlockLink(block: b) { BlockSection(block: b, density: density) }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var footer: some View {
        HStack(spacing: 6) {
            if let note = entry.note {
                Text(note.text).lineLimit(1)
            } else {
                Text("Updated \(entry.date.formatted(date: .omitted, time: .shortened))")
            }
            Spacer(minLength: 4)
            Button(intent: RefreshRiverWidgetsIntent()) {
                Image(systemName: "arrow.clockwise")
                    .accessibilityLabel(Text("Refresh"))
            }
            .buttonStyle(.plain)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }

    private func message(_ note: BlockNote) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Wordmark(layout: .inline, height: 14)
            Spacer(minLength: 0)
            Text(note.text).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // Lock Screen, StandBy, the Apple Watch Smart Stack.

    @ViewBuilder private var rectangular: some View {
        if let b = entry.blocks.first {
            VStack(alignment: .leading, spacing: 1) {
                Label(b.title, systemImage: BlockStyle.symbol(for: b.key))
                    .font(.caption.weight(.semibold)).lineLimit(1)
                    .widgetAccentable()
                if let v = b.value, !v.isEmpty {
                    Text(v).font(.headline).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                }
                if let line = b.lines.first {
                    Text("\(line.label) · \(line.value ?? "")").font(.caption).lineLimit(1)
                } else if let c = b.caption {
                    Text(c).font(.caption).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text((entry.note ?? .chooseBlocks).text).font(.caption).lineLimit(3)
        }
    }

    @ViewBuilder private var circular: some View {
        let b = entry.blocks.first
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Image(systemName: BlockStyle.symbol(for: b?.key ?? "")).font(.caption)
                // A count fits the circle; an amount does not — then the symbol alone.
                if let v = b?.value, v.count <= 4 {
                    Text(v).font(.title3.weight(.bold)).monospacedDigit().minimumScaleFactor(0.6)
                }
            }
            .widgetAccentable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("\(b?.title ?? "RIVER ERP") \(b?.value ?? "")"))
    }

    @ViewBuilder private var inline: some View {
        if let b = entry.blocks.first {
            Label("\(b.title) \(b.value ?? "")", systemImage: BlockStyle.symbol(for: b.key))
        } else {
            Text(verbatim: "RIVER ERP")
        }
    }
}

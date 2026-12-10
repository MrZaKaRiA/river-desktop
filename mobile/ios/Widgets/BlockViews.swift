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
            Text(v)
                .font(size.weight(.bold))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(.numericText())
                .widgetAccentable()
        }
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

/// A block as a section: title, figure, caption, chart and lines.
struct BlockSection: View {
    let block: WidgetSnapshot
    var lines: Int
    var chartHeight: CGFloat = 48

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            BlockHeader(block: block)
            BlockValue(block: block)
            if let c = block.caption, !c.isEmpty {
                Text(c).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            if let chart = block.chart, !chart.points.isEmpty {
                BlockChart(chart: chart).frame(height: chartHeight)
            }
            if lines > 0 && !block.lines.isEmpty {
                // With a chart above, three lines: the chart says the rest.
                BlockLines(block: block, max: block.chart == nil ? lines : min(lines, 3))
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

    // Home Screen and Today View, every size (the Duo's inner screen gets the
    // large and extra-large ones).
    @ViewBuilder private var home: some View {
        if entry.blocks.isEmpty {
            message(entry.note ?? .chooseBlocks)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                switch family {
                case .systemSmall:
                    smallBlock(entry.blocks[0])
                case .systemMedium:
                    if entry.blocks.count == 1 { mediumSingle(entry.blocks[0]) } else { grid(Array(entry.blocks.prefix(2)), columns: 2, lines: 2, chart: 34) }
                case .systemLarge:
                    if entry.blocks.count == 1 {
                        BlockLink(block: entry.blocks[0]) { BlockSection(block: entry.blocks[0], lines: 5, chartHeight: 96) }
                    } else {
                        stack(Array(entry.blocks.prefix(3)))
                    }
                default: // systemExtraLarge
                    grid(Array(entry.blocks.prefix(4)), columns: 2, lines: 4, chart: 64)
                }
                Spacer(minLength: 0)
                if family != .systemSmall { footer }
            }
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
                    BlockLines(block: b, max: 4).frame(maxWidth: .infinity)
                }
            }
        }
    }

    private func grid(_ blocks: [WidgetSnapshot], columns: Int, lines: Int, chart: CGFloat) -> some View {
        Grid(horizontalSpacing: 14, verticalSpacing: 12) {
            ForEach(Array(stride(from: 0, to: blocks.count, by: columns)), id: \.self) { start in
                GridRow(alignment: .top) {
                    ForEach(blocks[start..<min(start + columns, blocks.count)]) { b in
                        BlockLink(block: b) { BlockSection(block: b, lines: lines, chartHeight: chart) }
                    }
                }
            }
        }
    }

    private func stack(_ blocks: [WidgetSnapshot]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.element.id) { i, b in
                if i > 0 { Divider() }
                BlockLink(block: b) { BlockSection(block: b, lines: blocks.count > 2 ? 2 : 3, chartHeight: 36) }
            }
        }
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

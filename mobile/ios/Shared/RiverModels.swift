import Foundation

/// One block of a home-screen widget, as the server composes it
/// (GET /api/mobile/home-widgets/{key}, MobileHomeWidgetsController in the
/// RIVER repo). Every figure is the dashboard's own: nothing is computed on
/// the phone but the chart's geometry.
struct WidgetSnapshot: Codable, Hashable, Identifiable {
    var key: String
    var title: String
    var value: String?
    var caption: String?
    var lines: [Line]
    var chart: Chart?
    var link: String?
    /// When the phone read it (not sent by the server).
    var readAt: Date?

    var id: String { key }

    struct Line: Codable, Hashable {
        var label: String
        var value: String?
        /// danger · warning · success · nil
        var tone: String?
    }

    struct Chart: Codable, Hashable {
        /// bars · line
        var kind: String
        var signed: Bool
        var axis: Bool
        var points: [Point]

        struct Point: Codable, Hashable {
            var label: String
            var value: Double
        }
    }

    enum CodingKeys: String, CodingKey { case key, title, value, caption, lines, chart, link, readAt }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        title = (try? c.decode(String.self, forKey: .title)) ?? key
        value = c.lossyString(.value)
        caption = c.lossyString(.caption)
        lines = (try? c.decode([Line].self, forKey: .lines)) ?? []
        chart = try? c.decode(Chart.self, forKey: .chart)
        link = c.lossyString(.link)
        readAt = try? c.decode(Date.self, forKey: .readAt)
    }

    init(key: String, title: String, value: String?, caption: String?, lines: [Line], chart: Chart?, link: String?, readAt: Date? = nil) {
        self.key = key; self.title = title; self.value = value; self.caption = caption
        self.lines = lines; self.chart = chart; self.link = link; self.readAt = readAt
    }
}

extension WidgetSnapshot.Line {
    enum CodingKeys: String, CodingKey { case label, value, tone }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        label = c.lossyString(.label) ?? ""
        value = c.lossyString(.value)
        tone = c.lossyString(.tone)
    }
}

extension WidgetSnapshot.Chart {
    enum CodingKeys: String, CodingKey { case kind, signed, axis, points }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        kind = (try? c.decode(String.self, forKey: .kind)) ?? "bars"
        signed = (try? c.decode(Bool.self, forKey: .signed)) ?? false
        axis = (try? c.decode(Bool.self, forKey: .axis)) ?? true
        points = (try? c.decode([Point].self, forKey: .points)) ?? []
    }
}

extension WidgetSnapshot.Chart.Point {
    enum CodingKeys: String, CodingKey { case label, value }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        label = c.lossyString(.label) ?? ""
        if let v = try? c.decode(Double.self, forKey: .value) { value = v }
        else { value = Double(c.lossyString(.value) ?? "") ?? 0 }
    }
}

/// A block the server offers THIS person (GET /api/mobile/home-widgets).
struct CatalogEntry: Codable, Hashable, Identifiable {
    var key: String
    var title: String
    var description: String?
    var available: Bool
    var id: String { key }

    enum CodingKeys: String, CodingKey { case key, title, description, available }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        title = c.lossyString(.title) ?? key
        description = c.lossyString(.description)
        available = (try? c.decode(Bool.self, forKey: .available)) ?? true
    }
}

/// What only the page knows, pushed with RiverShell.setWidgetContext
/// (lib/homeWidgets.js): the company it shows, its language and the person's
/// Quick actions tiles (icons as PNG data URLs, drawn from the app's own icon
/// registry, black on transparent — tinted here).
struct WidgetContext: Codable, Hashable {
    var companyId: String
    var locale: String
    var quickActions: [QuickTile]

    struct QuickTile: Codable, Hashable, Identifiable {
        var label: String
        /// A path of the RIVER instance, or `river:palette` (the search palette).
        var url: String?
        var icon: String?
        var id: String { (url ?? "") + label }

        /// The PNG behind the data URL.
        var iconData: Data? {
            guard let icon, let comma = icon.firstIndex(of: ",") else { return nil }
            return Data(base64Encoded: String(icon[icon.index(after: comma)...]))
        }
    }
}

extension KeyedDecodingContainer {
    /// A string, a number or null — the server sends figures as strings, but
    /// a block written later may not.
    func lossyString(_ key: Key) -> String? {
        if let s = try? decode(String.self, forKey: key) { return s }
        if let i = try? decode(Int.self, forKey: key) { return String(i) }
        if let d = try? decode(Double.self, forKey: key) { return String(d) }
        return nil
    }
}

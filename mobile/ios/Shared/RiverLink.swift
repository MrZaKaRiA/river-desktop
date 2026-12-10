import Foundation

/// The app's own links, used by widgets, controls, notifications and the
/// Home Screen quick action:
///
///   rivererp://open?path=/treasury   open that page of the chosen instance
///   rivererp://palette               the page's search palette (⌘K)
///   rivererp://change-server         forget the server, ask for another
enum RiverLink: Equatable {
    case open(path: String)
    case palette
    case changeServer

    static let scheme = "rivererp"

    var url: URL {
        switch self {
        case .open(let path):
            var c = URLComponents()
            c.scheme = Self.scheme
            c.host = "open"
            c.queryItems = [URLQueryItem(name: "path", value: path)]
            return c.url!
        case .palette: return URL(string: "\(Self.scheme)://palette")!
        case .changeServer: return URL(string: "\(Self.scheme)://change-server")!
        }
    }

    init?(url: URL) {
        guard url.scheme == Self.scheme else { return nil }
        switch url.host {
        case "open":
            let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "path" })?.value ?? "/"
            guard path.hasPrefix("/"), !path.hasPrefix("//") else { return nil }
            self = .open(path: path)
        case "palette": self = .palette
        case "change-server": self = .changeServer
        default: return nil
        }
    }

    /// A tile's or a block's target as the page writes it: a path, or
    /// `river:palette`.
    static func from(target: String?) -> RiverLink? {
        guard let target, !target.isEmpty else { return nil }
        if target == "river:palette" { return .palette }
        if target.hasPrefix("/") && !target.hasPrefix("//") { return .open(path: target) }
        return nil
    }
}

import Foundation
import Security

/// What the app and its widgets share: the RIVER server this phone chose,
/// the session the widgets read with, the context the page pushes (company,
/// language, quick-action tiles) and each block's last snapshot (shown when
/// the phone is offline).
///
/// It lives in a shared Keychain access group (Config/*.entitlements), not
/// an App Group: the session cookie is a credential, and a keychain group
/// works on every signing team, free ones included. Items are readable after
/// the first unlock (widgets refresh on a locked phone) and never leave this
/// device in a backup.
///
/// The Android twin is ServerStore.java + HomeWidgets.prefs.
enum SharedStore {

    private static let service = "ma.river.erp.shared"

    /// `$(AppIdentifierPrefix)ma.river.erp.shared`, expanded into Info.plist
    /// at build time (RiverKeychainGroup).
    private static let group: String? = {
        let g = Bundle.main.object(forInfoDictionaryKey: "RiverKeychainGroup") as? String
        return (g?.isEmpty == false && g?.contains("$(") == false) ? g : nil
    }()

    // MARK: raw items

    static func data(_ key: String) -> Data? {
        for useGroup in [true, false] where useGroup == false || group != nil {
            var q = base(key, useGroup: useGroup)
            q[kSecReturnData] = true
            q[kSecMatchLimit] = kSecMatchLimitOne
            var out: CFTypeRef?
            if SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data {
                return d
            }
        }
        return nil
    }

    static func set(_ value: Data?, for key: String) {
        for useGroup in [true, false] where useGroup == false || group != nil {
            SecItemDelete(base(key, useGroup: useGroup) as CFDictionary)
        }
        guard let value else { return }
        // The shared group first; without it (a build signed without the
        // keychain entitlement) the app keeps its own copy and only the
        // widgets go without.
        for useGroup in [true, false] where useGroup == false || group != nil {
            var q = base(key, useGroup: useGroup)
            q[kSecValueData] = value
            q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            if SecItemAdd(q as CFDictionary, nil) == errSecSuccess { return }
        }
    }

    private static func base(_ key: String, useGroup: Bool) -> [CFString: Any] {
        var q: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: key,
        ]
        if useGroup, let group { q[kSecAttrAccessGroup] = group }
        return q
    }

    private static func get<T: Decodable>(_ key: String, as: T.Type) -> T? {
        data(key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func put<T: Encodable>(_ value: T?, for key: String) {
        set(value.flatMap { try? JSONEncoder().encode($0) }, for: key)
    }

    // MARK: the server

    /// The chosen RIVER origin (« https://erp.shi.co.ma »), nil until chosen.
    static var server: String? {
        get { data("server").flatMap { String(data: $0, encoding: .utf8) } }
        set { set(newValue?.data(using: .utf8), for: "server") }
    }

    /// Forgets the server and everything read from it.
    static func forgetServer() {
        for key in ["server", "session", "context", "catalog"] { set(nil, for: key) }
        for key in snapshotKeys { set(nil, for: "snap." + key) }
        snapshotKeys = []
    }

    // MARK: the session the widgets read with

    struct Session: Codable {
        /// « name=value; name2=value2 » for the server's host.
        var cookieHeader: String
        var savedAt: Date
    }

    static var session: Session? {
        get { get("session", as: Session.self) }
        set { put(newValue, for: "session") }
    }

    // MARK: what the page pushes

    static var context: WidgetContext? {
        get { get("context", as: WidgetContext.self) }
        set { put(newValue, for: "context") }
    }

    static var catalog: [CatalogEntry]? {
        get { get("catalog", as: [CatalogEntry].self) }
        set { put(newValue, for: "catalog") }
    }

    // MARK: snapshots (the last figures, shown offline)

    private static var snapshotKeys: [String] {
        get { get("snapkeys", as: [String].self) ?? [] }
        set { put(newValue, for: "snapkeys") }
    }

    static func snapshot(_ key: String) -> WidgetSnapshot? {
        get("snap." + key, as: WidgetSnapshot.self)
    }

    static func save(_ snap: WidgetSnapshot) {
        put(snap, for: "snap." + snap.key)
        if !snapshotKeys.contains(snap.key) { snapshotKeys.append(snap.key) }
    }
}

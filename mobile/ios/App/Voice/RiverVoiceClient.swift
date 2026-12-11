import Foundation

/// The pairing an App Intent needs, and the calls it makes.
///
/// Two ways in: a pairing token (Keychain, written by the page's « pair this
/// phone »), else the app's own signed-in session (the shared Keychain the
/// widgets read).
///
/// Why a Keychain item and not the WebView's localStorage: an App Intent
/// can be run by Siri while the app is not on screen, and the WKWebView
/// that holds the SPA's session does not exist at that moment. The
/// pairing therefore has to live somewhere native. The SPA writes it once
/// (see RiverVoicePairingPlugin) and the intents read it from then on.
enum RiverVoicePairing {

    private static let service = "ma.river.erp.voice"
    private static let account = "pairing"

    struct Pairing: Codable {
        let baseURL: String
        let token: String
    }

    /// Store — called from the app when the user pairs this phone.
    static func save(baseURL: String, token: String) throws {
        let data = try JSONEncoder().encode(Pairing(baseURL: baseURL, token: token))

        // Delete first: SecItemAdd fails with errSecDuplicateItem rather
        // than replacing, so re-pairing a phone would silently keep the
        // old token.
        SecItemDelete([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ] as CFDictionary)

        let status = SecItemAdd([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecValueData: data,
            // The intent must be able to read this while the phone is
            // locked in a car mount — but only on this device, never in a
            // backup restored onto another one.
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ] as CFDictionary, nil)

        guard status == errSecSuccess else { throw RiverVoiceError.keychain(status) }
    }

    static func load() throws -> Pairing {
        var item: CFTypeRef?
        let status = SecItemCopyMatching([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
            kSecReturnData: true,
            kSecMatchLimit: kSecMatchLimitOne,
        ] as CFDictionary, &item)

        guard status == errSecSuccess, let data = item as? Data else {
            throw RiverVoiceError.notPaired
        }
        return try JSONDecoder().decode(Pairing.self, from: data)
    }

    static func clear() {
        SecItemDelete([
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: service,
            kSecAttrAccount: account,
        ] as CFDictionary)
    }
}

enum RiverVoiceError: Error, LocalizedError {
    case notPaired
    case keychain(OSStatus)
    /// The server answered, and its answer is already a spoken sentence.
    case spoken(String)
    case transport

    var errorDescription: String? {
        switch self {
        case .notPaired:
            return NSLocalizedString("river.voice.not_paired", value: "Open RIVER ERP and sign in first, then ask again.", comment: "")
        case .keychain:
            return NSLocalizedString("river.voice.keychain", value: "RIVER could not read its saved connection on this phone.", comment: "")
        case .spoken(let sentence):
            // The server writes in the user's own language; passing it
            // through unchanged is the whole point.
            return sentence
        case .transport:
            return NSLocalizedString("river.voice.offline", value: "RIVER is unreachable. Check your connection and try again.", comment: "")
        }
    }
}

/// Every reply from the voice endpoints carries `spoken`, whatever the
/// status code — that is the contract the server keeps, so that a failure
/// is something Siri can say out loud rather than a silence the driver has
/// to interpret.
struct RiverVoiceReply: Decodable {
    let ok: Bool?
    let status: String?
    let spoken: String?
    let answer: String?          // /voice/ask uses `answer`
    let pendingId: String?
    let sessionId: String?
    let reference: String?
    let text: String?            // echoed back so a disambiguation can retry
    let choices: [Choice]?

    struct Choice: Decodable {
        let id: String
        let name: String
    }

    enum CodingKeys: String, CodingKey {
        case ok, status, spoken, answer, reference, text, choices
        case pendingId = "pending_id"
        case sessionId = "session_id"
    }

    /// What Siri should say. Never empty: a reply with nothing to say is
    /// itself reported, because silence is the one outcome a driver cannot
    /// act on.
    var sentence: String {
        if let spoken, !spoken.isEmpty { return spoken }
        if let answer, !answer.isEmpty { return answer }
        return NSLocalizedString("river.voice.no_answer", value: "RIVER answered, but said nothing. Try again.", comment: "")
    }
}

enum RiverVoiceClient {

    /// A driver will not wait thirty seconds at a red light.
    private static let timeout: TimeInterval = 20

    static func post(_ path: String, body: [String: Any]) async throws -> RiverVoiceReply {
        try await send(path, method: "POST", body: body, query: nil)
    }

    static func get(_ path: String, query: [String: String] = [:]) async throws -> RiverVoiceReply {
        try await send(path, method: "GET", body: nil, query: query.map { URLQueryItem(name: $0.key, value: $0.value) })
    }

    /// A JSON ARRAY, for the endpoints that answer a list rather than a
    /// sentence — today only the contacts lookup behind the EntityQuery.
    ///
    /// It takes `[URLQueryItem]` rather than a dictionary because the list
    /// endpoint repeats one key (`ids[]=…&ids[]=…`), which a dictionary
    /// cannot express.
    ///
    /// A failure here is thrown, not spoken: this runs while Siri is
    /// resolving a parameter, before there is a turn to speak into. The
    /// system reports "no matches" and asks again, which is the right
    /// behaviour — the alternative is resolving to the wrong customer.
    static func list<T: Decodable>(_ path: String, query: [URLQueryItem]) async throws -> [T] {
        let (data, code) = try await raw(path, method: "GET", body: nil, query: query)

        guard (200...299).contains(code) else {
            if code == 401 { throw RiverVoiceError.notPaired }
            throw RiverVoiceError.transport
        }
        guard let rows = try? JSONDecoder().decode([T].self, from: data) else {
            throw RiverVoiceError.transport
        }
        return rows
    }

    private static func send(_ path: String, method: String, body: [String: Any]?, query: [URLQueryItem]?) async throws -> RiverVoiceReply {
        let (data, code) = try await raw(path, method: method, body: body, query: query)
        let reply = try? JSONDecoder().decode(RiverVoiceReply.self, from: data)

        // 2xx is the happy path. Anything else still carries a sentence to
        // read out — a refusal the driver needs to hear is not an error to
        // swallow.
        if (200...299).contains(code) {
            guard let reply else { throw RiverVoiceError.transport }
            return reply
        }
        if code == 401 {
            throw RiverVoiceError.notPaired
        }
        throw RiverVoiceError.spoken(reply?.sentence ?? RiverVoiceError.transport.errorDescription!)
    }

    /// Without a pairing token, the app's own sign-in: the session the app
    /// saves for its widgets (shared Keychain), so Siri answers as soon as the
    /// person has signed in to RIVER ERP once — no separate pairing step.
    private static let sessionClient: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.timeoutIntervalForRequest = timeout
        return URLSession(configuration: c, delegate: RiverAPI.NoRedirect(), delegateQueue: nil)
    }()

    private static func raw(_ path: String, method: String, body: [String: Any]?, query: [URLQueryItem]?) async throws -> (Data, Int) {
        if let pairing = try? RiverVoicePairing.load() {
            return try await rawWithToken(pairing, path, method: method, body: body, query: query)
        }

        var request: URLRequest
        switch RiverAPI.sessionRequest(path, method: method) {
        case .success(let r): request = r
        case .failure: throw RiverVoiceError.notPaired
        }
        if let query, !query.isEmpty, let url = request.url,
           var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.queryItems = query
            request.url = components.url
        }
        request.timeoutInterval = timeout
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await sessionClient.data(for: request)
        } catch {
            throw RiverVoiceError.transport
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        // A redirect is the login page, 419 an expired session: both mean
        // « sign in again », which is what notPaired says.
        if (300..<400).contains(code) || code == 419 { return (data, 401) }
        return (data, code)
    }

    private static func rawWithToken(_ pairing: RiverVoicePairing.Pairing, _ path: String, method: String,
                                     body: [String: Any]?, query: [URLQueryItem]?) async throws -> (Data, Int) {
        guard var components = URLComponents(string: pairing.baseURL.hasSuffix("/")
            ? String(pairing.baseURL.dropLast()) + path
            : pairing.baseURL + path) else {
            throw RiverVoiceError.transport
        }
        if let query, !query.isEmpty {
            components.queryItems = query
        }
        guard let url = components.url else { throw RiverVoiceError.transport }

        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("Bearer \(pairing.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            // A dropped connection mid-answer lands here. It is turned
            // into one spoken sentence by RiverVoiceError.transport
            // rather than a silence the driver has to interpret.
            throw RiverVoiceError.transport
        }

        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }
}

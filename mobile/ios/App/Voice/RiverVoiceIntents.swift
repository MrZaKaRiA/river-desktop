import AppIntents
import Foundation

/// RIVER's App Intents — the part that lets the business be run by voice
/// with both hands on the wheel.
///
/// TYPECHECKED, NOT YET BUILT FOR iOS: checked 2026-11-19 against Apple's
/// 27.2 SDK (App Intents, Swift 5 and 6) by scripts/ios-typecheck.sh.
/// The first Xcode build on a device is still the first real run.
///
/// Why App Intents and not another Shortcut:
///   · A downloaded .shortcut can only be run by name, and it brings the
///     Shortcuts app forward. An App Intent with `openAppWhenRun = false`
///     runs without anything coming on screen, which is the difference
///     between "usable while driving" and "illegal while driving".
///   · `requestConfirmation` makes Siri read the summary back and wait for
///     a spoken yes. That is exactly the two-turn contract the server
///     enforces at /api/voice/document/draft → /confirm; the intent does
///     not invent it, it mirrors it.
///   · An `@Parameter` typed as `RiverContactEntity` lets the SYSTEM ask
///     « lequel ? » against real customers, instead of the app guessing
///     which Ahmed was meant.
///
/// iOS 16 is the floor for App Intents. The Capacitor project ships with
/// IPHONEOS_DEPLOYMENT_TARGET = 15.0, so every type here is availability-
/// gated rather than silently raising the floor for the whole app.
///
/// THE ONE RULE EVERYTHING HERE OBEYS
/// ----------------------------------
/// A driver cannot read a screen. So: every answer is one short sentence;
/// a write is read back and confirmed out loud before it happens; a
/// failure says what failed rather than going quiet; and nothing speaks a
/// customer's phone, e-mail or ICE unless it was asked for.

// MARK: - Shared helpers

/// Wrap a sentence the SERVER wrote — already short, already in the
/// user's own language, already stripped of anything a speech engine
/// would read as punctuation — as something Siri can say.
///
/// The server is the single source of spoken wording on purpose: a
/// sentence composed here would be a second voice, in one language, that
/// nobody tests.
@available(iOS 16.0, *)
func riverDialog(_ sentence: String) -> IntentDialog {
    IntentDialog(stringLiteral: sentence)
}

/// Amounts on the wire, in a form the server's parser reads the same way
/// every time.
///
/// `String(4000.0)` is "4000.0" and `"\(amount)"` follows the device
/// locale, so a French phone would send "4 000,5" — a thousands separator
/// the parser would have to guess at. `en_US_POSIX` pins it to a plain
/// dot, and a whole number is sent without a fractional part at all.
@available(iOS 16.0, *)
func riverAmountString(_ amount: Double) -> String {
    if amount == amount.rounded(), abs(amount) < 1e15 {
        return String(Int64(amount))
    }
    return String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), amount)
}

/// The two things RIVER can be asked to create by voice.
@available(iOS 16.0, *)
enum RiverDocumentKind {
    case quote
    case invoice

    /// The word the server's parser recognises. A protocol token, not
    /// user-facing text — the sentence the DRIVER hears is composed by
    /// the server, in his own language.
    var keyword: String {
        switch self {
        case .quote: return "devis"
        case .invoice: return "facture"
        }
    }
}

// MARK: - Ask a question

@available(iOS 16.0, *)
struct AskRiverIntent: AppIntent {
    static let title: LocalizedStringResource = "Ask RIVER"
    static let description = IntentDescription("Ask RIVER a question about the business and hear the answer.")

    /// The whole point: no app on screen, nothing to look at.
    static let openAppWhenRun: Bool = false

    /// iOS 26 replaced `openAppWhenRun` with `supportedModes`; the old flag
    /// still answers for iOS 16 to 25. Background only: nothing on screen.
    @available(iOS 26.0, macOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "Question", requestValueDialog: "What do you want to ask RIVER?")
    var question: String

    static var parameterSummary: some ParameterSummary {
        Summary("Ask RIVER \(\.$question)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let reply = try await RiverVoiceClient.post("/api/voice/ask", body: ["question": question])

        // The dialog is what a driver gets. The snippet is a bonus for the
        // times this is run from the phone in a hand, and carries nothing
        // the dialog does not already say out loud.
        return .result(
            dialog: riverDialog(reply.sentence),
            view: RiverSentenceSnippet(sentence: reply.sentence)
        )
    }
}

// MARK: - Creating a document, in two turns

/// The shared half of "create a quote" and "create an invoice".
///
/// Both intents do exactly the same thing with a different keyword, and
/// they exist as two intents rather than one with a picker because
/// « nouvelle facture dans RIVER » is a sentence a person says, while
/// « nouveau document de type facture » is not.
@available(iOS 16.0, *)
enum RiverDocumentFlow {

    /// draft → read back → spoken yes → confirm.
    ///
    /// `requestConfirmation` is the read-back. If the driver says no, says
    /// nothing, or says something that is not clearly yes, it throws, and
    /// this function's only job at that point is to make sure the draft it
    /// created server-side is dismissed rather than left waiting for a
    /// stray "oui" a minute later.
    static func run(text: String, contactID: String?, confirmingWith intent: some AppIntent) async throws -> String {
        var body: [String: Any] = ["text": text]
        if let contactID { body["contact_id"] = contactID }

        // TURN ONE — the server parses, prices it with the company's own
        // VAT rules and answers with one sentence. Nothing is written.
        let draft = try await RiverVoiceClient.post("/api/voice/document/draft", body: body)

        // Anything that is not a confirmable draft — a refusal, a sentence
        // it could not read, several customers of that name, a currency it
        // will not convert — is already a sentence explaining itself.
        // Speak it and stop. Guessing past this point is how a driver ends
        // up with an invoice addressed to the wrong company.
        guard draft.status == "confirm", let pendingID = draft.pendingId else {
            throw RiverVoiceError.spoken(draft.sentence)
        }

        // TURN TWO — Siri reads the total back and waits for a spoken yes.
        //
        // iOS 18 replaced requestConfirmation(result:confirmationActionName:)
        // with the dialog form, and the iOS 26 SDK — the one App Store
        // uploads need since 28 April 2026 — flags the old one deprecated.
        // The new call on iOS 18 and later, the old one below it: the app
        // still installs on iOS 16 and 17.
        do {
            if #available(iOS 18.0, macOS 15.0, *) {
                try await intent.requestConfirmation(
                    actionName: .go,
                    dialog: riverDialog(draft.sentence)
                )
            } else {
                try await intent.requestConfirmation(
                    result: .result(dialog: riverDialog(draft.sentence)),
                    confirmationActionName: .go
                )
            }
        } catch {
            // Said no, or said nothing. Cancel the draft rather than
            // leaving it to time out: five minutes is long enough for a
            // "oui" meant for something else to land on it.
            _ = try? await RiverVoiceClient.post(
                "/api/voice/document/cancel",
                body: ["pending_id": pendingID]
            )
            throw error
        }

        let created = try await RiverVoiceClient.post(
            "/api/voice/document/confirm",
            body: ["pending_id": pendingID, "answer": "oui"]
        )

        return created.sentence
    }

    /// Compose the sentence the server's parser reads.
    ///
    /// NO CURRENCY WORD IS APPENDED, deliberately. The phone does not know
    /// the company's currency and must not assume one; a bare amount means
    /// "the company's own currency", which is the only thing that is true
    /// for every RIVER tenant. An amount spoken in another currency is
    /// refused out loud by the server, which is the correct outcome — a
    /// rate nobody heard is a rate nobody agreed to.
    ///
    /// The customer's name goes in the sentence because the parser needs a
    /// customer to parse; the resolved `contact_id` travels beside it and
    /// is what the server actually uses, so a name that is ambiguous in
    /// text is not ambiguous in effect.
    static func sentence(kind: RiverDocumentKind, customer: RiverContactEntity, what: String, amount: Double) -> String {
        "\(kind.keyword) pour \(customer.name), \(what), \(riverAmountString(amount))"
    }
}

@available(iOS 16.0, *)
struct CreateQuoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Create a quote in RIVER"
    static let description = IntentDescription(
        "Say who it is for, what it is and how much. RIVER reads the total back and waits for a spoken yes before creating anything."
    )

    static let openAppWhenRun: Bool = false

    /// iOS 26 replaced `openAppWhenRun` with `supportedModes`; the old flag
    /// still answers for iOS 16 to 25. Background only: nothing on screen.
    @available(iOS 26.0, macOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    /// Typed as the entity, so the SYSTEM resolves « pour Ahmed » against
    /// real customers and asks which one when more than one matches.
    @Parameter(title: "Customer", requestValueDialog: "Which customer is this quote for?")
    var customer: RiverContactEntity

    @Parameter(title: "What for", requestValueDialog: "What is it for?")
    var what: String

    @Parameter(title: "Amount", requestValueDialog: "How much?")
    var amount: Double

    static var parameterSummary: some ParameterSummary {
        Summary("Create a quote for \(\.$customer) — \(\.$what), \(\.$amount)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let sentence = try await RiverDocumentFlow.run(
            text: RiverDocumentFlow.sentence(kind: .quote, customer: customer, what: what, amount: amount),
            contactID: customer.id,
            confirmingWith: self
        )

        return .result(dialog: riverDialog(sentence))
    }
}

@available(iOS 16.0, *)
struct CreateInvoiceIntent: AppIntent {
    static let title: LocalizedStringResource = "Create an invoice in RIVER"
    static let description = IntentDescription(
        "Say who it is for, what it is and how much. RIVER reads the total back and waits for a spoken yes before creating anything."
    )

    static let openAppWhenRun: Bool = false

    /// iOS 26 replaced `openAppWhenRun` with `supportedModes`; the old flag
    /// still answers for iOS 16 to 25. Background only: nothing on screen.
    @available(iOS 26.0, macOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "Customer", requestValueDialog: "Which customer is this invoice for?")
    var customer: RiverContactEntity

    @Parameter(title: "What for", requestValueDialog: "What is it for?")
    var what: String

    @Parameter(title: "Amount", requestValueDialog: "How much?")
    var amount: Double

    static var parameterSummary: some ParameterSummary {
        Summary("Create an invoice for \(\.$customer) — \(\.$what), \(\.$amount)")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let sentence = try await RiverDocumentFlow.run(
            text: RiverDocumentFlow.sentence(kind: .invoice, customer: customer, what: what, amount: amount),
            contactID: customer.id,
            confirmingWith: self
        )

        return .result(dialog: riverDialog(sentence))
    }
}

/// One whole sentence, the way a person actually talks in a car:
/// « fais un devis pour Atlas, transport Casablanca Tanger, quatre mille ».
///
/// The typed intents above are better when Siri has to ask — she can
/// disambiguate a customer properly. This one is better when the driver
/// already knows exactly what he wants to say and wants to say it once.
/// Both end in the same two-turn confirmation.
@available(iOS 16.0, *)
struct CreateRiverDocumentIntent: AppIntent {
    static let title: LocalizedStringResource = "Create a quote or invoice in RIVER"
    static let description = IntentDescription(
        "Say what to bill and for whom, in one sentence. RIVER reads the total back and waits for a spoken yes before creating anything."
    )

    static let openAppWhenRun: Bool = false

    /// iOS 26 replaced `openAppWhenRun` with `supportedModes`; the old flag
    /// still answers for iOS 16 to 25. Background only: nothing on screen.
    @available(iOS 26.0, macOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @Parameter(
        title: "What to create",
        requestValueDialog: "What should I create? For example: a quote for Atlas, transport Casablanca Tangier, four thousand."
    )
    var request: String

    static var parameterSummary: some ParameterSummary {
        Summary("Create \(\.$request) in RIVER")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        // No contact id: the server resolves the name out of the sentence.
        // When several customers match, it answers `choice` with up to
        // three names in one spoken sentence, which RiverDocumentFlow
        // throws as `.spoken` — Siri reads it and the driver repeats with
        // the fuller name. That is deliberately NOT a silent best guess.
        let sentence = try await RiverDocumentFlow.run(
            text: request,
            contactID: nil,
            confirmingWith: self
        )

        return .result(dialog: riverDialog(sentence))
    }
}

// MARK: - Read-backs

@available(iOS 16.0, *)
struct LastRiverDocumentIntent: AppIntent {
    static let title: LocalizedStringResource = "Last document number in RIVER"
    static let description = IntentDescription("Hear the number and total of the last document created by voice.")

    static let openAppWhenRun: Bool = false

    /// iOS 26 replaced `openAppWhenRun` with `supportedModes`; the old flag
    /// still answers for iOS 16 to 25. Background only: nothing on screen.
    @available(iOS 26.0, macOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        let reply = try await RiverVoiceClient.get("/api/voice/document/last")

        return .result(
            dialog: riverDialog(reply.sentence),
            view: RiverSentenceSnippet(sentence: reply.sentence)
        )
    }
}

@available(iOS 16.0, *)
struct RiverInvoiceStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Invoice status in RIVER"
    static let description = IntentDescription("Hear where a customer's invoice stands and what is still owed.")

    static let openAppWhenRun: Bool = false

    /// iOS 26 replaced `openAppWhenRun` with `supportedModes`; the old flag
    /// still answers for iOS 16 to 25. Background only: nothing on screen.
    @available(iOS 26.0, macOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    /// The entity again, so « où en est la facture d'Ahmed » resolves the
    /// same way it does when creating one. Asking about the wrong Ahmed is
    /// a smaller mistake than invoicing him, but it is the same mistake.
    @Parameter(title: "Customer", requestValueDialog: "Which customer?")
    var customer: RiverContactEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Invoice status for \(\.$customer) in RIVER")
    }

    func perform() async throws -> some IntentResult & ProvidesDialog & ShowsSnippetView {
        // The id travels beside the name: Siri has already asked « lequel ? »
        // and the driver answered. The name alone sent two « Ahmed
        // Transport » back to the same question (VoiceDocumentController::status).
        let reply = try await RiverVoiceClient.get(
            "/api/voice/document/status",
            query: ["client": customer.name, "contact_id": customer.id]
        )

        return .result(
            dialog: riverDialog(reply.sentence),
            view: RiverSentenceSnippet(sentence: reply.sentence)
        )
    }
}

// MARK: - Pairing self-test

/// « RIVER est-il connecté ? » — the one to run in the driveway.
///
/// It answers who you are and which company, and nothing else. A token
/// that was revoked, mis-pasted or minted against another company fails
/// here, with the phone still in your hand instead of on the ring road.
@available(iOS 16.0, *)
struct RiverSelfTestIntent: AppIntent {
    static let title: LocalizedStringResource = "Check RIVER is connected"
    static let description = IntentDescription("Hear who this phone is signed in as, and for which company.")

    static let openAppWhenRun: Bool = false

    /// iOS 26 replaced `openAppWhenRun` with `supportedModes`; the old flag
    /// still answers for iOS 16 to 25. Background only: nothing on screen.
    @available(iOS 26.0, macOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try await RiverVoiceClient.get("/api/voice/self-test")

        return .result(dialog: riverDialog(reply.sentence))
    }
}

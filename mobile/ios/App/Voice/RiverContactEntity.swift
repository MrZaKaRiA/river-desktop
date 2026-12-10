import AppIntents
import Foundation

/// A customer, as Siri understands it.
///
/// TYPECHECKED, NOT YET BUILT FOR iOS: checked 2026-11-19 against Apple's
/// 27.2 SDK (App Intents, Swift 5 and 6) by scripts/ios-typecheck.sh.
/// The first Xcode build on a device is still the first real run.
///
/// WHY THIS TYPE EXISTS
/// --------------------
/// Without it, « fais une facture pour Ahmed » makes the app guess which
/// Ahmed, or refuse. An `AppEntity` with an `EntityQuery` hands that problem
/// to the system: Siri asks « lequel ? », reads the candidates out, and the
/// intent receives a resolved customer instead of a string it has to match.
/// That is the whole difference between a voice feature that works with two
/// customers in the database and one that works with two thousand.
///
/// WHAT IT DELIBERATELY DOES NOT CARRY
/// -----------------------------------
/// No phone, no e-mail, no ICE. This query runs on the phone, unattended,
/// whenever Siri is unsure — and what an entity carries is cached by the
/// system, can appear in Spotlight and is visible in a snippet. The server
/// endpoint behind it (`/api/voice/contacts/lookup`) returns id, name and
/// city and nothing else, so there is no second place where this decision
/// could be made differently. `/api/voice/contacts/search`, which does
/// return contact details, is closed to a phone's token.
///
/// The city is here because it is the thing that tells two Ahmeds apart
/// out loud. It is the least that still lets a human choose.
@available(iOS 16.0, *)
struct RiverContactEntity: AppEntity, Identifiable {

    /// The server's contact id. A ULID, opaque here on purpose.
    let id: String

    /// `@Property` exposes these to the Shortcuts editor, so someone
    /// building an automation can use "Name of Customer" as a step's
    /// input. Nothing in this app reads them that way.
    ///
    /// Assigning a `@Property` in `init` typechecks (2026-11-19,
    /// scripts/ios-typecheck.sh).
    @Property(title: "Name")
    var name: String

    @Property(title: "City")
    var city: String?

    init(id: String, name: String, city: String?) {
        self.id = id
        self.name = name
        self.city = city
    }

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Customer")
    }

    /// What the system shows, and what Siri reads when she asks which one.
    /// The subtitle is what disambiguates; without it two rows called
    /// "Ahmed Transport" are indistinguishable in the picker.
    var displayRepresentation: DisplayRepresentation {
        if let city, !city.isEmpty {
            return DisplayRepresentation(title: "\(name)", subtitle: "\(city)")
        }
        return DisplayRepresentation(title: "\(name)")
    }

    static let defaultQuery = RiverContactQuery()
}

/// The shape the server speaks. Kept separate from the entity so the wire
/// format and the system-facing type can change independently.
struct RiverContactDTO: Decodable {
    let id: String
    let name: String
    let city: String?
}

/// Resolving what Siri heard against real customers.
///
/// `EntityStringQuery` — not plain `EntityQuery` — because the input is a
/// SPOKEN name, never an identifier the user could have typed.
/// `entities(matching:)` is the half that makes « pour Ahmed » work; the
/// system calls it, gets more than one result, and runs the disambiguation
/// itself.
@available(iOS 16.0, *)
struct RiverContactQuery: EntityStringQuery {

    /// Identifiers the system saved earlier — in a Shortcuts action the
    /// user built once and runs every week, for instance — turned back
    /// into entities.
    ///
    /// A customer that has been deleted, or that belongs to a company the
    /// user has since left, simply is not returned. The server decides
    /// that, through its own company scope; nothing is filtered here,
    /// because a filter here would be a second opinion that could differ.
    func entities(for identifiers: [RiverContactEntity.ID]) async throws -> [RiverContactEntity] {
        guard !identifiers.isEmpty else { return [] }

        let query = identifiers.map { URLQueryItem(name: "ids[]", value: $0) }

        return try await fetch(query)
    }

    /// What Siri heard. The server matches exact name, then prefix, then
    /// "contains" — speech-to-text drops punctuation and casing, so
    /// "ahmed transport" has to find "Ahmed Transport S.A.R.L.".
    func entities(matching string: String) async throws -> [RiverContactEntity] {
        let needle = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }

        return try await fetch([URLQueryItem(name: "q", value: needle)])
    }

    /// Shown when the user taps the parameter in the Shortcuts editor
    /// rather than speaking. Empty on purpose: there is no "recent
    /// customers" endpoint that does not amount to publishing the
    /// customer list to the phone, and this parameter is spoken in
    /// practice.
    func suggestedEntities() async throws -> [RiverContactEntity] {
        []
    }

    private func fetch(_ query: [URLQueryItem]) async throws -> [RiverContactEntity] {
        let rows: [RiverContactDTO] = try await RiverVoiceClient.list(
            "/api/voice/contacts/lookup",
            query: query
        )

        return rows.map { RiverContactEntity(id: $0.id, name: $0.name, city: $0.city) }
    }
}

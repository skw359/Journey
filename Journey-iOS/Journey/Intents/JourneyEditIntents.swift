// Siri and Shortcuts actions that rename a saved journey or change its travel mode, through the
// same server calls as the app. With no journey chosen they act on the last journey, which is
// picked from a fresh list before anything is asked, so a trip saved meanwhile can't become the
// target. Success is only reported once the server has accepted the change.

import AppIntents
import Foundation

struct RenameJourneyIntent: AppIntent {
    static let title: LocalizedStringResource = "Rename Journey"
    static let description = IntentDescription(
        "Renames a saved journey. Leave Journey empty to rename your last journey.",
        categoryName: "Journeys"
    )

    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Journey", description: "Leave empty for your last journey.")
    var journey: JourneyEntity?

    @Parameter(title: "New Name", inputOptions: String.IntentInputOptions(capitalizationType: .words))
    var name: String?

    static var parameterSummary: some ParameterSummary {
        When(\.$journey, .hasAnyValue) {
            Summary("Rename \(\.$journey) to \(\.$name)")
        } otherwise: {
            Summary("Rename last journey to \(\.$name)")
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<JourneyEntity> & ProvidesDialog {
        let catalog = JourneyCatalog.shared
        do {
            let target = try await JourneyTarget.resolve(journey, in: catalog)
            let requested: String
            if let name {
                requested = name
            } else {
                requested = try await $name.requestValue("What would you like to name \u{201C}\(target.displayName)\u{201D}?")
            }
            let saved = try await catalog.rename(target.id, to: requested)
            let subject = journey == nil ? "your last journey" : "\u{201C}\(target.displayName)\u{201D}"
            return .result(
                value: JourneyEntity(summary: target.with(name: saved)),
                dialog: "Renamed \(subject) to \u{201C}\(saved)\u{201D}."
            )
        } catch {
            throw JourneyIntentError(error)
        }
    }
}

struct SetJourneyTravelModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Travel Mode"
    static let description = IntentDescription(
        "Changes how a saved journey was traveled: walk, scooter, drive, train, metro or flight. Leave Journey empty to change your last journey.",
        categoryName: "Journeys"
    )

    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Journey", description: "Leave empty for your last journey.")
    var journey: JourneyEntity?

    @Parameter(title: "Travel Mode")
    var mode: JourneyTravelMode?

    static var parameterSummary: some ParameterSummary {
        When(\.$journey, .hasAnyValue) {
            Summary("Set \(\.$journey) to \(\.$mode)")
        } otherwise: {
            Summary("Set last journey to \(\.$mode)")
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<JourneyEntity> & ProvidesDialog {
        let catalog = JourneyCatalog.shared
        do {
            let target = try await JourneyTarget.resolve(journey, in: catalog)
            let chosen: JourneyTravelMode
            if let mode {
                chosen = mode
            } else {
                chosen = try await $mode.requestValue("How did you travel on \u{201C}\(target.displayName)\u{201D}?")
            }
            try await catalog.setTravelMode(target.id, to: chosen)
            let subject = journey == nil ? "your last journey, \u{201C}\(target.displayName)\u{201D}," : "\u{201C}\(target.displayName)\u{201D}"
            return .result(
                value: JourneyEntity(summary: target.with(travelMode: chosen.rawValue)),
                dialog: "Marked \(subject) as \(chosen.withArticle)."
            )
        } catch {
            throw JourneyIntentError(error)
        }
    }
}

enum JourneyTarget {
    /// The chosen journey, checked against a fresh list, or the last journey when none was chosen.
    static func resolve(_ entity: JourneyEntity?, in catalog: JourneyCatalog) async throws -> JourneySummary {
        guard let entity else { return try await catalog.latest() }
        guard let found = try await catalog.journey(id: entity.id, maxAge: 0) else {
            throw JourneyIntentError.journeyNotFound
        }
        return found
    }
}

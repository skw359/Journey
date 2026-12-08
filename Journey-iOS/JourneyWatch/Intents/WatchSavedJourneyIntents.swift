// Siri and Shortcuts actions on the watch about saved journeys: hear the last one, rename it,
// change its travel mode, and hear totals for a period. The watch can't reach the server, so each
// asks the iPhone (PhoneLink.ask), which answers with the same words its own Siri uses. Nothing
// is queued: if the iPhone can't be reached, Siri says so.

import AppIntents
import Foundation

struct GetLastJourneyIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Last Journey"
    static let description = IntentDescription(
        "Says where and when your last saved journey was, how far it went and how long it took. Needs your iPhone nearby.",
        categoryName: "Journeys"
    )

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try await SavedJourneys.ask(.lastJourney)
        return .result(dialog: "\(reply.spoken)")
    }
}

struct RenameLastJourneyIntent: AppIntent {
    static let title: LocalizedStringResource = "Rename Last Journey"
    static let description = IntentDescription(
        "Renames your last saved journey. Needs your iPhone nearby.",
        categoryName: "Journeys"
    )

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "New Name")
    var name: String?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        // The journey is fixed before asking, so the rename can't land on a trip saved meanwhile.
        let target = try await SavedJourneys.lastJourneyID()
        let newName: String
        if let name {
            newName = name
        } else {
            newName = try await $name.requestValue("What would you like to name \u{201C}\(target.name)\u{201D}?")
        }
        let reply = try await SavedJourneys.ask(.rename(journeyID: target.id, name: newName))
        return .result(dialog: "\(reply.spoken)")
    }
}

struct SetLastJourneyTravelModeIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Last Journey's Travel Mode"
    static let description = IntentDescription(
        "Changes how your last saved journey was traveled. Needs your iPhone nearby.",
        categoryName: "Journeys"
    )

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Travel Mode")
    var mode: JourneyTravelMode?

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let target = try await SavedJourneys.lastJourneyID()
        let chosen: JourneyTravelMode
        if let mode {
            chosen = mode
        } else {
            chosen = try await $mode.requestValue("How did you travel on \u{201C}\(target.name)\u{201D}?")
        }
        let reply = try await SavedJourneys.ask(.setTravelMode(journeyID: target.id, mode: chosen))
        return .result(dialog: "\(reply.spoken)")
    }
}

struct JourneyStatisticsIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Journey Statistics"
    static let description = IntentDescription(
        "Says how many journeys you took over a period, how far and how long. Needs your iPhone nearby.",
        categoryName: "Journeys"
    )

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Period", default: .allTime)
    var period: JourneyPeriod

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let reply = try await SavedJourneys.ask(.statistics(period))
        return .result(dialog: "\(reply.spoken)")
    }
}

enum SavedJourneys {
    /// Asks the iPhone, and turns a refusal (server offline, no journeys…) into an error Siri says.
    @MainActor
    static func ask(_ action: WatchJourneyRequest.Action) async throws -> WatchJourneyReply {
        let reply = try await PhoneLink.shared.ask(WatchJourneyRequest(action))
        guard reply.succeeded else { throw WatchJourneyError.phone(reply.spoken) }
        return reply
    }

    @MainActor
    static func lastJourneyID() async throws -> (id: String, name: String) {
        let reply = try await ask(.lastJourney)
        guard let id = reply.journeyID else { throw WatchJourneyError.phoneNeedsUpdate }
        return (id, reply.journeyName ?? "your last journey")
    }
}

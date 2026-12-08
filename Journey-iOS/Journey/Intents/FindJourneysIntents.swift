// Siri and Shortcuts actions that search saved journeys and read one journey's details. The
// Shortcuts app also gets a generated "Find Journeys" action with conditions and sorting from
// JourneyEntityQuery; this one adds Siri phrases and a spoken answer.

import AppIntents
import Foundation

struct FindJourneysIntent: AppIntent {
    static let title: LocalizedStringResource = "Search Journeys"
    static let description = IntentDescription(
        "Finds saved journeys by name or city, travel mode and period, sorted by date or distance.",
        categoryName: "Journeys"
    )

    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Name or City", description: "Matches journey names and the cities a journey passed.")
    var text: String?

    @Parameter(title: "Travel Mode")
    var travelMode: JourneyTravelMode?

    @Parameter(title: "Period", description: "Journeys that finished in this period.")
    var period: JourneyPeriod?

    @Parameter(title: "Sort By", default: .latest)
    var sort: JourneySort

    @Parameter(title: "Limit", inclusiveRange: (1, 1000))
    var limit: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Find \(\.$travelMode) journeys matching \(\.$text) from \(\.$period)") {
            \.$sort
            \.$limit
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[JourneyEntity]> & ProvidesDialog {
        // Nothing to narrow it down (Siri heard "Find trips"): ask what to look for.
        var text = text
        if text == nil, travelMode == nil, period == nil, sort == .latest {
            text = try await $text.requestValue("What should I look for? You can say a name or a city.")
        }

        let journeys: [JourneySummary]
        do {
            journeys = try await JourneyCatalog.shared.journeys()
        } catch {
            throw JourneyIntentError(error)
        }
        let found = Self.filter(journeys, text: text, mode: travelMode, period: period, sort: sort, limit: limit)
        let entities = found.map(JourneyEntity.init)

        let useMetric = JourneyPreferences.useMetric
        guard let first = found.first else {
            return .result(value: entities, dialog: "No journeys match.")
        }
        let dialog: String = found.count == 1
            ? "Found 1 journey: \(JourneySpeech.brief(first, useMetric: useMetric))."
            : "Found \(found.count) journeys. \(sort.leadIn) \(JourneySpeech.brief(first, useMetric: useMetric))."
        return .result(value: entities, dialog: "\(dialog)")
    }

    static func filter(
        _ journeys: [JourneySummary],
        text: String?,
        mode: JourneyTravelMode?,
        period: JourneyPeriod?,
        sort: JourneySort,
        limit: Int?,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> [JourneySummary] {
        var found = journeys
        if let text, !text.trimmingCharacters(in: .whitespaces).isEmpty {
            found = found.filter { JourneySearch.matches($0, text: text) }
        }
        if let mode {
            found = found.filter { $0.mode == mode }
        }
        if let interval = period?.interval(now: now, calendar: calendar) {
            found = found.filter { JourneySearch.finished($0, in: interval) }
        }
        found = JourneySearch.sorted(found, by: sort)
        if let limit { found = Array(found.prefix(max(limit, 0))) }
        return found
    }
}

struct GetJourneyDetailsIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Journey Details"
    static let description = IntentDescription(
        "Reads the latest details of a saved journey: where and when it was, distance, duration and travel mode.",
        categoryName: "Journeys"
    )

    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Journey")
    var journey: JourneyEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Get details of \(\.$journey)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<JourneyEntity> & ProvidesDialog {
        let found: JourneySummary
        do {
            guard let current = try await JourneyCatalog.shared.journey(id: journey.id) else {
                throw JourneyIntentError.journeyNotFound
            }
            found = current
        } catch {
            throw JourneyIntentError(error)
        }
        let spoken = JourneySpeech.summary(of: found, as: .named, useMetric: JourneyPreferences.useMetric)
        return .result(value: JourneyEntity(summary: found), dialog: "\(spoken)")
    }
}

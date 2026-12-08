// Answers the watch's questions about saved journeys (it can't reach the server itself), using the
// same catalog, wording and rules as the iPhone's own Siri actions.

import Foundation

struct WatchJourneyRequestHandler {
    var catalog: JourneyCatalog = .shared
    var hasPendingTrips: () -> Bool
    var useMetric: () -> Bool = { JourneyPreferences.useMetric }
    var now: () -> Date = { .now }
    var calendar: Calendar = .current

    func reply(to request: WatchJourneyRequest) async -> WatchJourneyReply {
        do {
            switch request.action {
            case .lastJourney:
                // Fresh, because the watch may go on to change this journey.
                let latest = try await catalog.latest()
                var spoken = JourneySpeech.summary(of: latest, as: .last, useMetric: useMetric(), now: now(), calendar: calendar)
                if hasPendingTrips() { spoken = "\(JourneyPreferences.pendingUploadNote) \(spoken)" }
                return .success(spoken, journeyID: latest.id, journeyName: latest.displayName)

            case .rename(let journeyID, let name):
                let saved = try await catalog.rename(journeyID, to: name)
                return .success("Renamed it to \u{201C}\(saved)\u{201D}.", journeyID: journeyID, journeyName: saved)

            case .setTravelMode(let journeyID, let mode):
                try await catalog.setTravelMode(journeyID, to: mode)
                return .success("Marked it as \(mode.withArticle).", journeyID: journeyID)

            case .statistics(let period):
                let journeys = try await catalog.journeys()
                let stats = JourneyStatistics.compute(journeys, in: period.interval(now: now(), calendar: calendar))
                return .success(stats.spoken(range: period.spokenRange, useMetric: useMetric()))
            }
        } catch {
            return .failure(JourneyIntentError(error).spoken)
        }
    }
}

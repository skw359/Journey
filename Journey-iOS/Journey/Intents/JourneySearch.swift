// Searching, filtering and sorting saved journeys for Siri and Shortcuts. It works on the full list
// the server sends (GET /api/routes isn't paged), so results cover every saved journey.

import AppIntents
import Foundation

enum JourneySearch {
    /// Words that say what kind of thing is wanted rather than which one: "my Dallas trip".
    private static let fillerWords: Set<String> = [
        "my", "the", "a", "an", "to", "from", "in", "at", "of", "and",
        "trip", "trips", "journey", "journeys"
    ]

    /// Lowercased, without accents or width differences, as the app's own search compares.
    nonisolated static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
    }

    /// True when every meaningful word of the search appears in the journey's name or the cities
    /// it passed. A search of only filler words matches nothing.
    static func matches(_ journey: JourneySummary, text: String) -> Bool {
        let words = normalized(text)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty && !fillerWords.contains($0) }
        guard !words.isEmpty else { return false }
        let haystack = normalized(([journey.name ?? ""] + journey.cities).joined(separator: " | "))
        return words.allSatisfy(haystack.contains)
    }

    /// Whether the journey finished inside the half-open range: completion time decides, the
    /// same moment "last journey" goes by.
    static func finished(_ journey: JourneySummary, in interval: DateInterval) -> Bool {
        guard let date = journey.completionDate else { return false }
        return date >= interval.start && date < interval.end
    }

    static func sorted(_ journeys: [JourneySummary], by sort: JourneySort) -> [JourneySummary] {
        switch sort {
        case .latest:
            journeys.sorted { JourneyCatalog.isOrderedBefore($1, $0) }
        case .oldest:
            journeys.sorted { JourneyCatalog.isOrderedBefore($0, $1) }
        case .longest:
            journeys.sorted { ($0.distanceMiles ?? 0, $1.id) > ($1.distanceMiles ?? 0, $0.id) }
        case .shortest:
            journeys.sorted { ($0.distanceMiles ?? 0, $0.id) < ($1.distanceMiles ?? 0, $1.id) }
        }
    }
}

enum JourneySort: String, AppEnum {
    case latest
    case oldest
    case longest
    case shortest

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Sort Order"

    static let caseDisplayRepresentations: [JourneySort: DisplayRepresentation] = [
        .latest: DisplayRepresentation(title: "Most Recent", synonyms: ["Latest", "Newest", "Most Recent", "Recent"]),
        .oldest: DisplayRepresentation(title: "Oldest", synonyms: ["Earliest", "First"]),
        .longest: DisplayRepresentation(title: "Longest", synonyms: ["Farthest", "Furthest", "Biggest"]),
        .shortest: DisplayRepresentation(title: "Shortest", synonyms: ["Smallest"])
    ]

    /// "The longest is…"
    var leadIn: String {
        switch self {
        case .latest: "The most recent is"
        case .oldest: "The oldest is"
        case .longest: "The longest is"
        case .shortest: "The shortest is"
        }
    }
}

/// One condition from the Shortcuts Find Journeys action.
enum JourneyCriterion: Sendable {
    case nameContains(String)
    case nameIs(String)
    case passesThrough(String)
    case startsIn(String)
    case endsIn(String)
    case mode(JourneyTravelMode?)
    case notMode(JourneyTravelMode?)
    case finishedBetween(Date, Date)
    case finishedBefore(Date)
    case finishedAfter(Date)
    case longerThan(Measurement<UnitLength>)
    case shorterThan(Measurement<UnitLength>)
    case lastedLongerThan(Measurement<UnitDuration>)
    case lastedShorterThan(Measurement<UnitDuration>)

    func matches(_ journey: JourneySummary) -> Bool {
        let n = JourneySearch.normalized
        switch self {
        case .nameContains(let text):
            return n(journey.name ?? "").contains(n(text))
        case .nameIs(let text):
            return n(journey.name ?? "") == n(text)
        case .passesThrough(let city):
            return journey.cities.contains { n($0).contains(n(city)) }
        case .startsIn(let city):
            return journey.origin.map { n($0).contains(n(city)) } ?? false
        case .endsIn(let city):
            return journey.destination.map { n($0).contains(n(city)) } ?? false
        case .mode(let mode):
            return journey.mode == mode
        case .notMode(let mode):
            return journey.mode != mode
        case .finishedBetween(let start, let end):
            guard let date = journey.completionDate else { return false }
            return date >= min(start, end) && date <= max(start, end)
        case .finishedBefore(let date):
            return journey.completionDate.map { $0 < date } ?? false
        case .finishedAfter(let date):
            return journey.completionDate.map { $0 > date } ?? false
        case .longerThan(let length):
            return journey.distanceMiles.map { $0 > length.converted(to: .miles).value } ?? false
        case .shorterThan(let length):
            return journey.distanceMiles.map { $0 < length.converted(to: .miles).value } ?? false
        case .lastedLongerThan(let duration):
            return journey.durationSeconds.map { Double($0) > duration.converted(to: .seconds).value } ?? false
        case .lastedShorterThan(let duration):
            return journey.durationSeconds.map { Double($0) < duration.converted(to: .seconds).value } ?? false
        }
    }
}

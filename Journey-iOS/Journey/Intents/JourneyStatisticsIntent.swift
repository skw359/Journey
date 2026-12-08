// Siri and Shortcuts action that totals saved journeys over a period: count, distance, time,
// the longest journey and a count per travel mode. A journey belongs to the period it finished
// in, the same moment "last journey" goes by. Totals cover the full list the server sends.

import AppIntents
import Foundation

struct JourneyStatistics: Equatable {
    struct ModeTotal: Equatable {
        var mode: JourneyTravelMode?
        var count: Int
        var miles: Double
    }

    var count = 0
    var totalMiles = 0.0
    var totalSeconds = 0
    /// Counted, but with no duration to add.
    var journeysWithoutDuration = 0
    var longest: JourneySummary?
    /// Most journeys first; journeys with no mode come last.
    var byMode: [ModeTotal] = []

    /// Totals for journeys that finished inside the half-open interval, or for all of them.
    static func compute(_ journeys: [JourneySummary], in interval: DateInterval?) -> JourneyStatistics {
        // The server's list has one entry per journey, but a repeated ID must still count once.
        var seen = Set<String>()
        let included = journeys.filter { journey in
            guard seen.insert(journey.id).inserted else { return false }
            guard let interval else { return true }
            return JourneySearch.finished(journey, in: interval)
        }

        var stats = JourneyStatistics()
        var modes: [JourneyTravelMode?: ModeTotal] = [:]
        for journey in included {
            let miles = journey.distanceMiles ?? 0
            stats.count += 1
            stats.totalMiles += miles
            if let seconds = journey.durationSeconds {
                stats.totalSeconds += seconds
            } else {
                stats.journeysWithoutDuration += 1
            }
            if miles > (stats.longest?.distanceMiles ?? -1) { stats.longest = journey }
            modes[journey.mode, default: ModeTotal(mode: journey.mode, count: 0, miles: 0)].count += 1
            modes[journey.mode]?.miles += miles
        }
        stats.byMode = modes.values.sorted { a, b in
            if (a.mode == nil) != (b.mode == nil) { return b.mode == nil }
            if a.count != b.count { return a.count > b.count }
            return (a.mode?.rawValue ?? "") < (b.mode?.rawValue ?? "")
        }
        return stats
    }

    /// "This week you took 4 journeys, covering 152 miles in 3 hours, 10 minutes. Your longest
    /// was “Saturday Drive” at 80 miles. That's 3 drives and 1 walk."
    func spoken(range: String, useMetric: Bool) -> String {
        guard count > 0 else {
            return range == JourneyPeriod.allTime.spokenRange
                ? "You don't have any saved journeys yet."
                : "You didn't take any journeys \(range)."
        }
        var sentences: [String] = []
        let journeys = count == 1 ? "1 journey" : "\(count) journeys"
        var totals = "covering \(JourneySpeech.spokenDistance(miles: totalMiles, useMetric: useMetric))"
        if let time = JourneySpeech.spokenDuration(seconds: totalSeconds) { totals += " in \(time)" }
        sentences.append("You took \(journeys) \(range), \(totals).")
        if count > 1, let longest, let miles = longest.distanceMiles {
            sentences.append("Your longest was \u{201C}\(longest.displayName)\u{201D} at \(JourneySpeech.spokenDistance(miles: miles, useMetric: useMetric)).")
        }
        let named = byMode.compactMap { total in total.mode.map { $0.counted(total.count) } }
        if named.count > 1 || (named.count == 1 && count > 1) {
            var parts = named
            if let other = byMode.first(where: { $0.mode == nil }) {
                parts.append(other.count == 1 ? "1 other" : "\(other.count) others")
            }
            sentences.append("That's \(parts.formatted(.list(type: .and))).")
        }
        if journeysWithoutDuration > 0 {
            sentences.append(journeysWithoutDuration == 1
                ? "1 journey has no recorded duration."
                : "\(journeysWithoutDuration) journeys have no recorded duration.")
        }
        return sentences.joined(separator: " ")
    }
}

struct JourneyStatisticsIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Journey Statistics"
    static let description = IntentDescription(
        "Totals your saved journeys over a period: how many, how far, how long, the longest one and a count per travel mode. A journey counts in the period it finished in.",
        categoryName: "Journeys"
    )

    static let supportedModes: IntentModes = .background
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Period", default: .allTime)
    var period: JourneyPeriod

    @Parameter(title: "Travel Mode", description: "Only count journeys of this mode.")
    var travelMode: JourneyTravelMode?

    @Parameter(title: "From", description: "Overrides Period: counts journeys that finished on or after this day.")
    var startDate: Date?

    @Parameter(title: "To", description: "Overrides Period: counts journeys that finished on or before this day.")
    var endDate: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Get journey statistics for \(\.$period)") {
            \.$travelMode
            \.$startDate
            \.$endDate
        }
    }

    init() {}

    init(period: JourneyPeriod) {
        self.period = period
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<JourneyStatisticsEntity> & ProvidesDialog {
        let calendar = Calendar.current
        let interval: DateInterval?
        let range: String
        if startDate != nil || endDate != nil {
            guard let custom = Self.dayRange(from: startDate, to: endDate, calendar: calendar) else {
                throw JourneyIntentError.invalidDateRange
            }
            interval = custom
            range = Self.spokenRange(custom, calendar: calendar)
        } else {
            interval = period.interval(now: .now, calendar: calendar)
            range = period.spokenRange
        }

        let journeys: [JourneySummary]
        do {
            journeys = try await JourneyCatalog.shared.journeys()
        } catch {
            throw JourneyIntentError(error)
        }
        let filtered = travelMode.map { mode in journeys.filter { $0.mode == mode } } ?? journeys
        let stats = JourneyStatistics.compute(filtered, in: interval)
        let spoken = stats.spoken(range: range, useMetric: JourneyPreferences.useMetric)
        return .result(value: JourneyStatisticsEntity(stats, summary: spoken), dialog: "\(spoken)")
    }

    /// Whole days from the start of the first to the end of the last, in the user's time zone.
    static func dayRange(from start: Date?, to end: Date?, calendar: Calendar) -> DateInterval? {
        let first = start.map { calendar.startOfDay(for: $0) } ?? .distantPast
        let last = end.flatMap { calendar.dateInterval(of: .day, for: $0)?.end } ?? .distantFuture
        guard first < last else { return nil }
        return DateInterval(start: first, end: last)
    }

    /// "between December 1 and December 7"
    static func spokenRange(_ interval: DateInterval, calendar: Calendar) -> String {
        var style = Date.FormatStyle.dateTime.month(.wide).day()
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        let hasStart = interval.start != .distantPast
        let hasEnd = interval.end != .distantFuture
        let lastDay = interval.end.addingTimeInterval(-1)
        switch (hasStart, hasEnd) {
        case (true, true): return "between \(interval.start.formatted(style)) and \(lastDay.formatted(style))"
        case (true, false): return "since \(interval.start.formatted(style))"
        case (false, true): return "through \(lastDay.formatted(style))"
        case (false, false): return JourneyPeriod.allTime.spokenRange
        }
    }
}

struct JourneyStatisticsEntity: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Journey Statistics"

    @Property(title: "Journey Count")
    var journeyCount: Int

    @Property(title: "Total Distance")
    var totalDistance: Measurement<UnitLength>

    @Property(title: "Total Duration")
    var totalDuration: Measurement<UnitDuration>

    @Property(title: "Longest Journey")
    var longestJourney: JourneyEntity?

    @Property(title: "By Travel Mode")
    var modeTotals: [JourneyModeTotalEntity]

    @Property(title: "Summary")
    var summary: String

    init() {
        journeyCount = 0
        totalDistance = Measurement(value: 0, unit: .miles)
        totalDuration = Measurement(value: 0, unit: .seconds)
        longestJourney = nil
        modeTotals = []
        summary = ""
    }

    init(_ stats: JourneyStatistics, summary: String) {
        self.init()
        journeyCount = stats.count
        totalDistance = Measurement(value: stats.totalMiles, unit: .miles)
        totalDuration = Measurement(value: Double(stats.totalSeconds), unit: .seconds)
        longestJourney = stats.longest.map(JourneyEntity.init)
        modeTotals = stats.byMode.map(JourneyModeTotalEntity.init)
        self.summary = summary
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(journeyCount) journeys", subtitle: "\(summary)")
    }
}

struct JourneyModeTotalEntity: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Travel Mode Total"

    @Property(title: "Travel Mode")
    var travelMode: JourneyTravelMode?

    @Property(title: "Journey Count")
    var journeyCount: Int

    @Property(title: "Distance")
    var distance: Measurement<UnitLength>

    init() {
        travelMode = nil
        journeyCount = 0
        distance = Measurement(value: 0, unit: .miles)
    }

    init(_ total: JourneyStatistics.ModeTotal) {
        self.init()
        travelMode = total.mode
        journeyCount = total.count
        distance = Measurement(value: total.miles, unit: .miles)
    }

    var displayRepresentation: DisplayRepresentation {
        let mode = travelMode.map { String(localized: $0.localizedStringResource) } ?? "Other"
        return DisplayRepresentation(title: "\(mode): \(journeyCount)")
    }
}

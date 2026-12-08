// The sentences Siri says about saved journeys, on the iPhone and (relayed) on the watch. Missing
// values are left out rather than guessed.

import Foundation

enum JourneySpeech {
    enum Subject {
        /// "Your last journey, “Morning Drive”, was…"
        case last
        /// "“Morning Drive” was…"
        case named
    }

    /// "Your last journey, “Morning Drive”, was today, from Ellicott City to Washington. You drove
    /// 38.4 miles in 54 minutes."
    static func summary(
        of journey: JourneySummary,
        as subject: Subject,
        useMetric: Bool,
        now: Date = .now,
        calendar: Calendar = .current
    ) -> String {
        let quotedName = journey.name.map { "\u{201C}\($0)\u{201D}" }
        let lead: String = switch subject {
        case .last: quotedName.map { "Your last journey, \($0)," } ?? "Your last journey"
        case .named: quotedName ?? "This journey"
        }

        var sentences: [String] = []
        let when = journey.completionDate.map { spokenDay($0, now: now, calendar: calendar) }
        let route = spokenRoute(journey)
        if when != nil || route != nil {
            sentences.append("\(lead) was \([when, route].compactMap { $0 }.joined(separator: ", ")).")
        } else if subject == .last, let quotedName {
            sentences.append("Your last journey is \(quotedName).")
        }

        let verb = journey.mode?.pastTenseVerb ?? "traveled"
        let distance = journey.distanceMiles.map { spokenDistance(miles: $0, useMetric: useMetric) }
        let duration = journey.durationSeconds.flatMap { spokenDuration(seconds: $0) }
        switch (distance, duration) {
        case let (distance?, duration?): sentences.append("You \(verb) \(distance) in \(duration).")
        case let (distance?, nil): sentences.append("You \(verb) \(distance).")
        case let (nil, duration?): sentences.append("It took \(duration).")
        case (nil, nil): break
        }

        return sentences.isEmpty ? "Journey doesn't have any details for that journey yet." : sentences.joined(separator: " ")
    }

    /// "“Morning Drive”, 38.4 miles on December 7", for lists of results.
    static func brief(_ journey: JourneySummary, useMetric: Bool, calendar: Calendar = .current) -> String {
        var text = "\u{201C}\(journey.displayName)\u{201D}"
        if let miles = journey.distanceMiles {
            text += ", \(spokenDistance(miles: miles, useMetric: useMetric))"
        }
        if let date = journey.completionDate {
            text += " on \(formatted(date, calendar: calendar, style: .dateTime.month(.wide).day()))"
        }
        return text
    }

    /// "today", "yesterday", "on Monday, December 7", or with the year when it isn't this year.
    static func spokenDay(_ date: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(date, inSameDayAs: yesterday) {
            return "yesterday"
        }
        var style = Date.FormatStyle.dateTime.weekday(.wide).month(.wide).day()
        if calendar.component(.year, from: date) != calendar.component(.year, from: now) {
            style = style.year()
        }
        return "on \(formatted(date, calendar: calendar, style: style))"
    }

    /// "from Ellicott City to Washington", or "in Austin" when it started and ended in one city.
    static func spokenRoute(_ journey: JourneySummary) -> String? {
        guard let origin = journey.origin else { return nil }
        guard let destination = journey.destination, destination != origin else { return "in \(origin)" }
        return "from \(origin) to \(destination)"
    }

    /// "38.4 miles", in the units chosen in Settings.
    static func spokenDistance(miles: Double, useMetric: Bool) -> String {
        let value = JourneyUnits.distance(fromMiles: max(miles, 0), useMetric: useMetric)
        return Measurement(value: value, unit: useMetric ? UnitLength.kilometers : .miles)
            .formatted(.measurement(
                width: .wide,
                usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(value >= 100 ? 0 : 1))
            ))
    }

    /// "1 hour, 5 minutes", or nil under a minute (the server keeps whole minutes).
    static func spokenDuration(seconds: Int) -> String? {
        guard seconds >= 60 else { return nil }
        return Duration.seconds(seconds)
            .formatted(.units(allowed: [.hours, .minutes], width: .wide, maximumUnitCount: 2))
    }

    private static func formatted(_ date: Date, calendar: Calendar, style: Date.FormatStyle) -> String {
        var style = style
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        if let locale = calendar.locale { style.locale = locale }
        return date.formatted(style)
    }
}

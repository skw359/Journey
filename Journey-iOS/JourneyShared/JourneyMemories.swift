// Which past journeys the Memories widget shows. The app uses the same picks to get their pictures ready.

import Foundation

nonisolated struct JourneyMemory: Equatable {
    enum Kind: Equatable {
        /// This date in an earlier year.
        case anniversary(yearsAgo: Int)
        /// Within three days of this date in an earlier year.
        case sameWeek
        case earlier
    }

    let entry: JourneySnapshot.Entry
    let kind: Kind

    var isAnniversary: Bool {
        if case .anniversary = kind { true } else { false }
    }
}

nonisolated extension JourneySnapshot {
    /// Anniversaries first, then this week in earlier years, then others that change weekly.
    /// Each year gives at most one of the first two, preferring a photo and then the longest.
    func memories(on date: Date, timeZone: TimeZone = .current, count: Int = 6) -> [JourneyMemory] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.startOfDay(for: date)
        guard let oldest = journeys.map(\.start).min(), oldest < today else { return [] }

        var anniversaries: [JourneyMemory] = []
        var sameWeek: [JourneyMemory] = []
        let years = calendar.component(.year, from: today) - calendar.component(.year, from: oldest) + 1
        for yearsAgo in 1...max(years, 1) {
            guard let day = anniversary(of: today, yearsAgo: yearsAgo, calendar: calendar),
                  let weekStart = calendar.date(byAdding: .day, value: -3, to: day.start),
                  let weekEnd = calendar.date(byAdding: .day, value: 3, to: day.end) else { continue }
            let nearby = journeys.filter { $0.start >= weekStart && $0.start < weekEnd }
            let onTheDay = nearby.filter { $0.start >= day.start && $0.start < day.end }
            if let entry = Self.best(of: onTheDay) {
                anniversaries.append(JourneyMemory(entry: entry, kind: .anniversary(yearsAgo: yearsAgo)))
            } else if let entry = Self.best(of: nearby) {
                sameWeek.append(JourneyMemory(entry: entry, kind: .sameWeek))
            }
        }

        let dated = Array((anniversaries + sameWeek).prefix(count))
        return dated + fillers(count: count - dated.count, before: today, excluding: Set(dated.map(\.entry.id)))
    }

    /// The memory for this time of day. It changes every four hours, staying on anniversaries
    /// when there are any. `skipping` moves further down the list.
    static func memory(from memories: [JourneyMemory], at date: Date, skipping: Int = 0,
                       calendar: Calendar = .current) -> JourneyMemory? {
        guard !memories.isEmpty else { return nil }
        let anniversaries = memories.count { $0.isAnniversary }
        let leading = anniversaries > 0 ? anniversaries : memories.count
        let day = calendar.ordinality(of: .day, in: .era, for: date) ?? 0
        let turn = day + calendar.component(.hour, from: date) / 4
        return memories[(turn % leading + skipping) % memories.count]
    }

    /// The day this many years before `today`. Feb 28 also covers a leap year's Feb 29, which
    /// other years don't have.
    private func anniversary(of today: Date, yearsAgo: Int, calendar: Calendar) -> DateInterval? {
        guard let past = calendar.date(byAdding: .year, value: -yearsAgo, to: today),
              let day = calendar.dateInterval(of: .day, for: past),
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) else { return nil }
        let isLastOfFebruary = calendar.component(.month, from: today) == 2 && calendar.component(.month, from: tomorrow) == 3
        guard isLastOfFebruary, let monthEnd = calendar.dateInterval(of: .month, for: past)?.end else { return day }
        return DateInterval(start: day.start, end: monthEnd)
    }

    private static func best(of entries: [Entry]) -> Entry? {
        entries.max {
            ($0.photo == nil ? 0 : 1, $0.miles, $0.id) < ($1.photo == nil ? 0 : 1, $1.miles, $1.id)
        }
    }

    /// Journeys over a month old in an order that changes weekly, those with photos first.
    private func fillers(count: Int, before today: Date, excluding used: Set<String>) -> [JourneyMemory] {
        guard count > 0 else { return [] }
        let week = Int((today.timeIntervalSinceReferenceDate / (7 * 86400)).rounded(.down))
        let cutoff = today.addingTimeInterval(-30 * 86400)
        return journeys
            .filter { $0.start < cutoff && !used.contains($0.id) }
            .map { (entry: $0, rank: ($0.photo == nil ? 1 : 0, Self.stableHash("\(week)-\($0.id)"))) }
            .sorted { $0.rank < $1.rank }
            .prefix(count)
            .map { JourneyMemory(entry: $0.entry, kind: .earlier) }
    }

    /// FNV-1a. Swift's own hashes differ between the app and the widget.
    private static func stableHash(_ text: String) -> UInt64 {
        text.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
    }
}

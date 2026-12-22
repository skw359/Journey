// The journey list the app leaves in the App Group for the widgets, and what they work out from it.

import Foundation

nonisolated struct JourneySnapshot: Codable, Equatable {
    nonisolated struct Entry: Codable, Equatable {
        let id: String
        let name: String
        let start: Date
        let miles: Double
    }

    var useMetric: Bool
    var journeys: [Entry]

    static let appGroup = "group.com.mason.Journey"

    private static var fileURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?
            .appendingPathComponent("widget-journeys.json")
    }

    static func load() -> JourneySnapshot? {
        guard let fileURL, let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? JSONDecoder().decode(JourneySnapshot.self, from: data)
    }

    func save() {
        guard let url = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func clear() {
        guard let fileURL else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }

    func week(containing date: Date, calendar: Calendar = .current) -> (miles: Double, count: Int) {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else { return (0, 0) }
        let inWeek = journeys.filter { $0.start >= week.start && $0.start < week.end }
        return (inWeek.reduce(0) { $0 + $1.miles }, inWeek.count)
    }

    /// The latest earlier year's longest journey on this date. Feb 29 shows on Feb 28 in other years.
    func onThisDay(_ date: Date, timeZone: TimeZone = .current) -> (entry: Entry, yearsAgo: Int)? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let today = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = today.year else { return nil }
        let isLeapYear = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
        let includesLeapDay = !isLeapYear && today.month == 2 && today.day == 28

        let matches = journeys.compactMap { entry -> (entry: Entry, yearsAgo: Int)? in
            let parts = calendar.dateComponents([.year, .month, .day], from: entry.start)
            guard let entryYear = parts.year, entryYear < year, parts.month == today.month,
                  parts.day == today.day || (includesLeapDay && parts.day == 29) else { return nil }
            return (entry, year - entryYear)
        }
        return matches.min { ($0.yearsAgo, -$0.entry.miles) < ($1.yearsAgo, -$1.entry.miles) }
    }

    func distanceText(miles: Double) -> String {
        let value = useMetric ? miles * 1.609344 : miles
        return value.formatted(.number.precision(.fractionLength(value < 100 ? 1 : 0)))
    }

    var distanceUnit: String { useMetric ? "km" : "mi" }

    static func url(forJourney id: String) -> URL? {
        var components = URLComponents()
        components.scheme = "journey"
        components.host = "journey"
        components.path = "/\(id)"
        return components.url
    }

    static func journeyID(from url: URL) -> String? {
        guard url.scheme == "journey", url.host() == "journey" else { return nil }
        let id = url.lastPathComponent
        return id.isEmpty || id == "/" ? nil : id
    }
}

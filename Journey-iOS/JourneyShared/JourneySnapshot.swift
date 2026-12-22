// The journey list the app leaves in the App Group for the widgets, and what they work out from it.

import Foundation

nonisolated struct JourneySnapshot: Codable, Equatable {
    nonisolated struct Entry: Codable, Equatable {
        let id: String
        let name: String
        let start: Date
        let miles: Double
        // Optional, so a list saved by an older version of the app still loads.
        var end: Date?
        var seconds: Int?
        /// The last city it passed through.
        var place: String?
        /// The cover photo's filename on the server.
        var photo: String?
    }

    var useMetric: Bool
    var journeys: [Entry]

    static let appGroup = "group.com.mason.Journey"
    static let lastJourneyWidgetKind = "LastJourney"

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

    /// The journey that finished last.
    var latest: Entry? {
        journeys.max { ($0.end ?? $0.start, $0.start, $0.id) < ($1.end ?? $1.start, $1.start, $1.id) }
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

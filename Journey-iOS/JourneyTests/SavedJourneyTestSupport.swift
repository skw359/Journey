import Foundation
@testable import Journey

/// Made-up journeys for the Siri, Shortcuts and Spotlight tests.
enum Fixture {
    static func journey(
        _ id: String,
        name: String? = "Journey",
        start: String? = nil,
        end: String? = nil,
        miles: String? = "1.00",
        duration: String? = "0h 10m",
        mode: String? = nil,
        cities: [String]? = nil
    ) -> JourneySummary {
        JourneySummary(
            id: id,
            name: name,
            date: nil,
            startTime: start,
            endTime: end,
            distance: miles,
            duration: duration,
            watchRecorded: false,
            waypointCount: 0,
            photoCount: 0,
            coverPhoto: nil,
            travelMode: mode,
            avgSpeed: nil,
            citiesPassed: cities,
            placesPassed: []
        )
    }

    /// New York time, US English, weeks starting Sunday.
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US")
        calendar.firstWeekday = 1
        return calendar
    }

    static func date(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }
}

/// A server stand-in that counts calls and can fail on demand.
@MainActor
final class FakeJourneyServer {
    var journeys: [JourneySummary]
    var fetchCount = 0
    var renames: [(String, String)] = []
    var modeChanges: [(String, String)] = []
    var failure: Error?
    var account: String? = "account-a"

    init(_ journeys: [JourneySummary]) {
        self.journeys = journeys
    }

    func catalog() -> JourneyCatalog {
        JourneyCatalog(
            api: JourneyCatalog.API(
                fetchJourneys: {
                    self.fetchCount += 1
                    if let failure = self.failure { throw failure }
                    return self.journeys
                },
                rename: { id, name in
                    if let failure = self.failure { throw failure }
                    self.renames.append((id, name))
                },
                setTravelMode: { id, mode in
                    if let failure = self.failure { throw failure }
                    self.modeChanges.append((id, mode))
                }
            ),
            currentAccount: { self.account },
            onFetch: { _, _ in }
        )
    }
}

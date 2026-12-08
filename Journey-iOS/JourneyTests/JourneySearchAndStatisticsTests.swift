import AppIntents
import XCTest
@testable import Journey

/// Searching and filtering journeys, calendar periods, statistics, and what Siri says.
@MainActor
final class JourneySearchAndStatisticsTests: XCTestCase {
    private let calendar = Fixture.calendar

    // MARK: Search

    func testSearchMatchesNamesAndCitiesIgnoringCaseAccentsAndFillerWords() {
        let dallas = Fixture.journey("1", name: "Dallas Business Trip")
        let newYork = Fixture.journey("2", name: "Weekend", cities: ["Newark", "New York"])
        let montreal = Fixture.journey("3", name: "Drive", cities: ["Montréal"])

        XCTAssertTrue(JourneySearch.matches(dallas, text: "dallas"))
        XCTAssertTrue(JourneySearch.matches(dallas, text: "my Dallas trip"))
        XCTAssertTrue(JourneySearch.matches(newYork, text: "trips to New York"))
        XCTAssertTrue(JourneySearch.matches(montreal, text: "Montreal"))
        XCTAssertFalse(JourneySearch.matches(dallas, text: "Austin"))
        XCTAssertFalse(JourneySearch.matches(dallas, text: "my trip"), "Filler words alone match nothing")
    }

    func testTwoJourneysWithTheSameCityBothMatchSoSiriCanAskWhichOne() {
        let journeys = [
            Fixture.journey("1", name: "Dallas Business Trip", end: "2026-11-01T12:00:00Z"),
            Fixture.journey("2", name: "Dallas Weekend", end: "2026-12-01T12:00:00Z"),
            Fixture.journey("3", name: "Houston", end: "2026-12-02T12:00:00Z")
        ]
        let found = FindJourneysIntent.filter(journeys, text: "Dallas", mode: nil, period: nil, sort: .latest, limit: nil)
        XCTAssertEqual(found.map(\.id), ["2", "1"])
    }

    func testFiltersByModeAndPeriodAndSortsByDistance() {
        let now = Fixture.date("2026-12-08T17:00:00Z")
        let journeys = [
            Fixture.journey("lastWeekFlight", end: "2026-12-01T15:00:00Z", miles: "900.00", mode: "flight"),
            Fixture.journey("lastWeekDrive", end: "2026-12-02T15:00:00Z", miles: "40.00", mode: "drive"),
            Fixture.journey("oldFlight", end: "2026-10-01T15:00:00Z", miles: "2000.00", mode: "flight"),
            Fixture.journey("thisWeekFlight", end: "2026-12-07T15:00:00Z", miles: "300.00", mode: "flight")
        ]
        let flights = FindJourneysIntent.filter(journeys, text: nil, mode: .flight, period: nil, sort: .latest, limit: 1, now: now, calendar: calendar)
        XCTAssertEqual(flights.map(\.id), ["thisWeekFlight"], "Most recent flight")

        let lastWeek = FindJourneysIntent.filter(journeys, text: nil, mode: nil, period: .lastWeek, sort: .longest, limit: nil, now: now, calendar: calendar)
        XCTAssertEqual(lastWeek.map(\.id), ["lastWeekFlight", "lastWeekDrive"])

        let longest = FindJourneysIntent.filter(journeys, text: nil, mode: nil, period: nil, sort: .longest, limit: 1, now: now, calendar: calendar)
        XCTAssertEqual(longest.map(\.id), ["oldFlight"])
    }

    func testShortcutsConditionsMatchTheRightJourneys() {
        let journey = Fixture.journey("1", name: "Commute", end: "2026-12-07T15:00:00Z", miles: "12.00", duration: "0h 40m", mode: "drive", cities: ["Ellicott City", "Baltimore"])
        XCTAssertTrue(JourneyCriterion.nameContains("comm").matches(journey))
        XCTAssertTrue(JourneyCriterion.passesThrough("baltimore").matches(journey))
        XCTAssertTrue(JourneyCriterion.startsIn("Ellicott").matches(journey))
        XCTAssertFalse(JourneyCriterion.endsIn("Ellicott").matches(journey))
        XCTAssertTrue(JourneyCriterion.mode(.drive).matches(journey))
        XCTAssertTrue(JourneyCriterion.longerThan(Measurement(value: 10, unit: .kilometers)).matches(journey))
        XCTAssertFalse(JourneyCriterion.longerThan(Measurement(value: 20, unit: .miles)).matches(journey))
        XCTAssertTrue(JourneyCriterion.lastedShorterThan(Measurement(value: 1, unit: .hours)).matches(journey))
        XCTAssertTrue(JourneyCriterion.finishedAfter(Fixture.date("2026-12-07T00:00:00Z")).matches(journey))
    }

    func testSortingByAMissingValuePutsThoseJourneysLast() {
        let journeys = [
            Fixture.journey("none", miles: nil),
            Fixture.journey("short", miles: "1.00"),
            Fixture.journey("long", miles: "9.00")
        ]
        let ascending = JourneyEntityQuery.sorted(journeys, by: .distance, ascending: true)
        XCTAssertEqual(ascending.map(\.id), ["short", "long", "none"])
        let descending = JourneyEntityQuery.sorted(journeys, by: .distance, ascending: false)
        XCTAssertEqual(descending.map(\.id), ["long", "short", "none"])
        XCTAssertEqual(JourneyEntityQuery.SortKey(\JourneyEntity.$distance), .distance)
        XCTAssertEqual(JourneyEntityQuery.SortKey(\JourneyEntity.$endDate), .finished)
    }

    // MARK: Periods

    func testAWeekThatCrossesTheEndOfDaylightSavingIsStillOneCalendarWeek() throws {
        // Tuesday, November 4, 2025 in New York; clocks went back on Sunday, November 2.
        let now = Fixture.date("2025-11-04T17:00:00Z")
        let thisWeek = try XCTUnwrap(JourneyPeriod.thisWeek.interval(now: now, calendar: calendar))
        XCTAssertEqual(thisWeek.start, Fixture.date("2025-11-02T04:00:00Z"))
        XCTAssertEqual(thisWeek.end, Fixture.date("2025-11-09T05:00:00Z"))

        let lastWeek = try XCTUnwrap(JourneyPeriod.lastWeek.interval(now: now, calendar: calendar))
        XCTAssertEqual(lastWeek.start, Fixture.date("2025-10-26T04:00:00Z"))
        XCTAssertEqual(lastWeek.end, thisWeek.start)

        let past7 = try XCTUnwrap(JourneyPeriod.past7Days.interval(now: now, calendar: calendar))
        XCTAssertEqual(past7.start, Fixture.date("2025-10-29T04:00:00Z"))
        XCTAssertEqual(past7.end, Fixture.date("2025-11-05T05:00:00Z"))

        XCTAssertNil(JourneyPeriod.allTime.interval(now: now, calendar: calendar))
    }

    func testLastMonthAcrossANewYear() throws {
        let lastMonth = try XCTUnwrap(JourneyPeriod.lastMonth.interval(now: Fixture.date("2027-01-15T17:00:00Z"), calendar: calendar))
        XCTAssertEqual(lastMonth.start, Fixture.date("2026-12-01T05:00:00Z"))
        XCTAssertEqual(lastMonth.end, Fixture.date("2027-01-01T05:00:00Z"))
    }

    func testCustomDateRangesCoverWholeDays() throws {
        let range = try XCTUnwrap(JourneyStatisticsIntent.dayRange(
            from: Fixture.date("2026-12-01T15:00:00Z"),
            to: Fixture.date("2026-12-07T15:00:00Z"),
            calendar: calendar
        ))
        XCTAssertEqual(range.start, Fixture.date("2026-12-01T05:00:00Z"))
        XCTAssertEqual(range.end, Fixture.date("2026-12-08T05:00:00Z"))
        XCTAssertEqual(JourneyStatisticsIntent.spokenRange(range, calendar: calendar), "between December 1 and December 7")
        XCTAssertNil(JourneyStatisticsIntent.dayRange(
            from: Fixture.date("2026-12-07T15:00:00Z"),
            to: Fixture.date("2026-12-01T15:00:00Z"),
            calendar: calendar
        ))
    }

    // MARK: Statistics

    func testStatisticsAddUpJourneysThatFinishedInThePeriod() {
        let interval = DateInterval(start: Fixture.date("2026-12-06T05:00:00Z"), end: Fixture.date("2026-12-13T05:00:00Z"))
        let journeys = [
            Fixture.journey("big", name: "Big Drive", end: "2026-12-06T05:00:00Z", miles: "100.00", duration: "2h 0m", mode: "drive"),
            Fixture.journey("small", end: "2026-12-07T15:00:00Z", miles: "50.00", duration: "1h 0m", mode: "drive"),
            Fixture.journey("walk", end: "2026-12-08T15:00:00Z", miles: "2.00", duration: "0h 30m", mode: "foot"),
            Fixture.journey("walk", end: "2026-12-08T15:00:00Z", miles: "2.00", duration: "0h 30m", mode: "foot"),
            Fixture.journey("atTheEnd", end: "2026-12-13T05:00:00Z", miles: "500.00", mode: "flight"),
            Fixture.journey("undated", miles: "70.00")
        ]
        let stats = JourneyStatistics.compute(journeys, in: interval)

        XCTAssertEqual(stats.count, 3, "Counts each journey once, includes the start instant and excludes the end instant")
        XCTAssertEqual(stats.totalMiles, 152, accuracy: 0.001)
        XCTAssertEqual(stats.totalSeconds, 3 * 3600 + 30 * 60)
        XCTAssertEqual(stats.longest?.id, "big")
        XCTAssertEqual(stats.byMode.map(\.mode), [.drive, .foot])
        XCTAssertEqual(stats.byMode.map(\.count), [2, 1])

        XCTAssertEqual(
            stats.spoken(range: "this week", useMetric: false),
            "You took 3 journeys this week, covering 152 miles in 3 hours, 30 minutes. Your longest was \u{201C}Big Drive\u{201D} at 100 miles. That's 2 drives and 1 walk."
        )
    }

    func testAllTimeIncludesUndatedJourneysAndSaysWhenADurationIsMissing() {
        let stats = JourneyStatistics.compute([
            Fixture.journey("1", miles: "3.00", duration: nil),
            Fixture.journey("2", miles: "1.00", duration: "0h 20m")
        ], in: nil)
        XCTAssertEqual(stats.count, 2)
        XCTAssertEqual(stats.journeysWithoutDuration, 1)
        XCTAssertTrue(stats.spoken(range: "in total", useMetric: true).hasSuffix("1 journey has no recorded duration."))
    }

    func testEmptyPeriodsAreSaidPlainly() {
        let empty = JourneyStatistics.compute([], in: nil)
        XCTAssertEqual(empty.spoken(range: "last week", useMetric: false), "You didn't take any journeys last week.")
        XCTAssertEqual(empty.spoken(range: JourneyPeriod.allTime.spokenRange, useMetric: false), "You don't have any saved journeys yet.")
    }

    // MARK: Speech

    func testTheLastJourneySummaryUsesOnlyRealValues() {
        let now = Fixture.date("2026-12-08T17:00:00Z")
        let full = Fixture.journey("1", name: "Weekend", end: "2026-11-30T15:00:00Z", miles: "38.40", duration: "0h 54m", mode: "drive", cities: ["Ellicott City", "Columbia", "Washington"])
        XCTAssertEqual(
            JourneySpeech.summary(of: full, as: .last, useMetric: false, now: now, calendar: calendar),
            "Your last journey, \u{201C}Weekend\u{201D}, was on Monday, November 30, from Ellicott City to Washington. You drove 38.4 miles in 54 minutes."
        )

        let sparse = Fixture.journey("2", name: nil, end: "2026-12-07T15:00:00Z", miles: "5.00", duration: nil, cities: ["Austin", "Austin"])
        XCTAssertEqual(
            JourneySpeech.summary(of: sparse, as: .last, useMetric: true, now: now, calendar: calendar),
            "Your last journey was yesterday, in Austin. You traveled 8.0 kilometers."
        )

        let named = Fixture.journey("3", name: "Lunch", miles: nil, duration: nil)
        XCTAssertEqual(JourneySpeech.summary(of: named, as: .named, useMetric: false, now: now, calendar: calendar), "Journey doesn't have any details for that journey yet.")
    }

    func testTheEntityKeepsItsIDAndTypedValues() {
        let summary = Fixture.journey("42", name: "Weekend", start: "2026-12-07T14:00:00Z", end: "2026-12-07T15:00:00Z", miles: "38.40", duration: "0h 54m", mode: "drive", cities: ["Ellicott City", "Washington"])
        let entity = JourneyEntity(summary: summary)
        let renamed = JourneyEntity(summary: summary.with(name: "Road Trip"))

        XCTAssertEqual(entity.id, renamed.id)
        XCTAssertEqual(renamed.name, "Road Trip")
        XCTAssertEqual(entity.distance?.converted(to: .miles).value ?? 0, 38.4, accuracy: 0.001)
        XCTAssertEqual(entity.duration?.converted(to: .minutes).value ?? 0, 54, accuracy: 0.001)
        XCTAssertEqual(entity.travelMode, .drive)
        XCTAssertEqual(entity.origin, "Ellicott City")
        XCTAssertEqual(entity.destination, "Washington")
        XCTAssertTrue(entity.subtitle.hasPrefix("Ellicott City \u{2192} Washington"))
        XCTAssertEqual(JourneyEntity(summary: Fixture.journey("x", name: nil)).name, "Journey")
    }

    func testSpotlightGetsSummaryFieldsButNoLocations() {
        let set = JourneyEntity(summary: Fixture.journey("1", name: "Weekend", cities: ["Austin"])).attributeSet
        XCTAssertEqual(set.title, "Weekend")
        XCTAssertNil(set.latitude)
        XCTAssertNil(set.longitude)
        XCTAssertNil(set.namedLocation)
        XCTAssertTrue(set.keywords?.contains("Austin") ?? false)
    }
}

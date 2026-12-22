import XCTest
@testable import Journey

/// What the widgets show, and when the watch offers to record.
@MainActor
final class WidgetAndDriveTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        calendar.firstWeekday = 2
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func snapshot(_ journeys: [(String, Date, Double)]) -> JourneySnapshot {
        JourneySnapshot(useMetric: false, journeys: journeys.map {
            JourneySnapshot.Entry(id: $0.0, name: $0.0, start: $0.1, miles: $0.2)
        })
    }

    func testWeekCountsOnlyThisWeek() {
        // 2026-12-21 is a Monday.
        let week = snapshot([("sunday", day(2026, 12, 20), 5), ("monday", day(2026, 12, 21), 2),
                             ("tuesday", day(2026, 12, 22), 3)])
            .week(containing: day(2026, 12, 23), calendar: calendar)
        XCTAssertEqual(week.miles, 5)
        XCTAssertEqual(week.count, 2)
    }

    private func memories(_ journeys: [(String, Date, Double)], on date: Date) -> [JourneyMemory] {
        snapshot(journeys).memories(on: date, timeZone: utc)
    }

    func testMemoriesStartWithTheLatestAnniversaryAndEachYearsLongest() {
        let found = memories([("old", day(2023, 12, 22), 50), ("short", day(2025, 12, 22), 1),
                              ("long", day(2025, 12, 22), 9), ("today", day(2026, 12, 22), 99)],
                             on: day(2026, 12, 22))
        XCTAssertEqual(found.prefix(2).map(\.entry.id), ["long", "old"])
        XCTAssertEqual(found.prefix(2).map(\.kind), [.anniversary(yearsAgo: 1), .anniversary(yearsAgo: 3)])
        XCTAssertFalse(found.contains { $0.entry.id == "today" })
    }

    func testMemoriesFallBackToTheSameWeekThenToOlderJourneys() {
        let found = memories([("near", day(2025, 12, 25), 1), ("far", day(2025, 12, 26), 1),
                              ("recent", day(2026, 12, 10), 1)], on: day(2026, 12, 22))
        XCTAssertEqual(found.map(\.entry.id), ["near", "far"])
        XCTAssertEqual(found.map(\.kind), [.sameWeek, .earlier])
    }

    func testTheSameWeekCrossesNewYear() {
        XCTAssertEqual(memories([("eve", day(2024, 12, 31), 1)], on: day(2026, 1, 2)).first?.kind, .sameWeek)
    }

    func testLeapDayShowsOnFebruary28InOtherYears() {
        let leap = [("leap", day(2024, 2, 29), 1.0)]
        XCTAssertEqual(memories(leap, on: day(2027, 2, 28)).first?.kind, .anniversary(yearsAgo: 3))
        XCTAssertEqual(memories(leap, on: day(2028, 2, 28)).first?.kind, .sameWeek)
        XCTAssertEqual(memories(leap, on: day(2028, 2, 29)).first?.kind, .anniversary(yearsAgo: 4))
    }

    func testAnAnniversaryStaysAllDayAndShuffleMovesOn() {
        let found = memories([("anniversary", day(2025, 12, 22), 1), ("a", day(2025, 6, 1), 1),
                              ("b", day(2025, 7, 1), 1)], on: day(2026, 12, 22))
        func shown(_ hour: Double, skipping: Int = 0) -> String? {
            let midnight = calendar.startOfDay(for: day(2026, 12, 22))
            return JourneySnapshot.memory(from: found, at: midnight + hour * 3600, skipping: skipping,
                                          calendar: calendar)?.entry.id
        }
        XCTAssertEqual(Set([0, 5, 9, 13, 17, 21].map { shown($0) }), ["anniversary"])
        XCTAssertEqual(Set((0..<3).map { shown(9, skipping: $0) }), ["anniversary", "a", "b"])
        XCTAssertEqual(shown(9, skipping: 3), "anniversary")
    }

    func testMemoriesPreferPhotosAndAreTheSameEveryTime() {
        var journeys = snapshot((1...20).map { ("\($0)", day(2026, 5, $0), 1) })
        for index in 0..<6 { journeys.journeys[index * 3].photo = "photo.jpg" }
        let found = journeys.memories(on: day(2026, 12, 22), timeZone: utc)
        XCTAssertEqual(found.count, 6)
        XCTAssertTrue(found.allSatisfy { $0.entry.photo != nil })
        XCTAssertEqual(found, journeys.memories(on: day(2026, 12, 22), timeZone: utc))
    }

    func testShuffleLastsUntilTheNextTurn() {
        let start = MemoryShuffle.turnStart(of: day(2026, 12, 22))
        let before = MemoryShuffle.skipping(at: start)
        MemoryShuffle.shuffle(at: start)
        MemoryShuffle.shuffle(at: start + 60)
        XCTAssertEqual(MemoryShuffle.skipping(at: start + 3 * 3600), before + 2)
        XCTAssertEqual(MemoryShuffle.skipping(at: start + 5 * 3600), 0)
    }

    func testTheHeatmapEndsTodayAndAddsUpEachDay() {
        // 2026-12-22 is a Tuesday, and weeks start on Monday here.
        let map = TravelHeatmap(journeys: snapshot([("a", day(2026, 12, 22), 3), ("b", day(2026, 12, 22), 4),
                                                    ("c", day(2026, 12, 14), 1), ("old", day(2026, 12, 13), 9)]).journeys,
                                weeks: 2, endingOn: day(2026, 12, 22) + 60, calendar: calendar)
        XCTAssertEqual(map.weeks.map(\.count), [7, 7])
        XCTAssertEqual(map.weeks[1].map { $0?.miles }, [0, 7, nil, nil, nil, nil, nil])
        XCTAssertEqual(map.weeks[0][0]?.level, 2)
        XCTAssertEqual(map.weeks[1][1]?.level, 4)
        XCTAssertEqual(map.miles, 8)
        XCTAssertEqual(map.activeDays, 2)
    }

    func testTheLastJourneyIsTheOneThatFinishedLast() {
        var journeys = snapshot([("long", day(2026, 12, 1), 1), ("short", day(2026, 12, 2), 1)])
        XCTAssertEqual(journeys.latest?.id, "short")
        journeys.journeys[0].end = day(2026, 12, 3)
        XCTAssertEqual(journeys.latest?.id, "long")
    }

    func testAListSavedByAnOlderVersionStillLoads() throws {
        let old = #"{"useMetric":true,"journeys":[{"id":"1","name":"Trip","start":0,"miles":2}]}"#
        let loaded = try JSONDecoder().decode(JourneySnapshot.self, from: Data(old.utf8))
        XCTAssertEqual(loaded.journeys.first?.id, "1")
        XCTAssertNil(loaded.journeys.first?.photo)
    }

    func testWidgetLinkRoundTrips() throws {
        let url = try XCTUnwrap(JourneySnapshot.url(forJourney: "abc-123"))
        XCTAssertEqual(JourneySnapshot.journeyID(from: url), "abc-123")
        XCTAssertNil(JourneySnapshot.journeyID(from: URL(string: "journey://pair?token=x")!))
    }

    func testTheStartWidgetFollowsTheRecording() {
        defer { JourneyWidgets.recordingChanged(startedAt: nil) }
        JourneyWidgets.recordingChanged(startedAt: now)
        XCTAssertEqual(RecordingStatus.startedAt, now)
        JourneyWidgets.distanceChanged(miles: 2, elapsed: 5)
        XCTAssertEqual(RecordingStatus.distanceText?.first, "0", "Too soon to reload")
        JourneyWidgets.distanceChanged(miles: 2, elapsed: 5, immediately: true)
        XCTAssertEqual(RecordingStatus.distanceText?.first == "0", false)
        JourneyWidgets.recordingChanged(startedAt: nil)
        XCTAssertNil(RecordingStatus.startedAt)
        XCTAssertNil(RecordingStatus.distanceText)
    }

    func testTheRecordingDistanceShowsTenthsOnlyWhenShort() {
        let shown = [0, 0.12, 5, 9.96, 12.6, 300].map { RecordingStatus.formatDistance(miles: $0, useMetric: false) }
        XCTAssertEqual(shown, ["0 mi", "0.1 mi", "5 mi", "10 mi", "13 mi", "300 mi"])
        XCTAssertEqual(RecordingStatus.formatDistance(miles: 5, useMetric: true), "8 km")
    }

    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func trip(_ samples: [(Double, DriveDetector.Motion)]) -> DriveDetector.Trip? {
        DriveDetector.currentTrip(in: samples.map {
            DriveDetector.Sample(start: now - $0.0 * 60, motion: $0.1)
        }, at: now)
    }

    func testASustainedDriveIsATrip() {
        XCTAssertEqual(trip([(10, .driving)])?.motion, .driving)
        XCTAssertNil(trip([(2, .driving)]))
    }

    func testAShortStopKeepsTheTripAndALongOneEndsIt() {
        XCTAssertEqual(trip([(20, .driving), (8, .still), (6, .driving)])?.start, now - 20 * 60)
        XCTAssertNil(trip([(20, .driving), (8, .still)]))
    }

    func testWalkingEndsTheTrip() {
        XCTAssertNil(trip([(10, .driving), (1, .onFoot)]))
    }

    func testATripIsOfferedOnce() throws {
        let drive = try XCTUnwrap(trip([(10, .driving)]))
        XCTAssertTrue(DriveDetector.isNew(drive, lastHandled: nil))
        XCTAssertFalse(DriveDetector.isNew(drive, lastHandled: now - 5 * 60))
        XCTAssertTrue(DriveDetector.isNew(drive, lastHandled: now - 60 * 60))
    }
}

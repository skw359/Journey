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

    func testOnThisDayPrefersTheLatestYearThenTheLongest() {
        let memory = snapshot([("old", day(2023, 12, 22), 50), ("short", day(2025, 12, 22), 1),
                               ("long", day(2025, 12, 22), 9), ("today", day(2026, 12, 22), 99)])
            .onThisDay(day(2026, 12, 22), timeZone: utc)
        XCTAssertEqual(memory?.entry.id, "long")
        XCTAssertEqual(memory?.yearsAgo, 1)
    }

    func testLeapDayShowsOnFebruary28InOtherYears() {
        let journeys = snapshot([("leap", day(2024, 2, 29), 1)])
        XCTAssertEqual(journeys.onThisDay(day(2027, 2, 28), timeZone: utc)?.entry.id, "leap")
        XCTAssertNil(journeys.onThisDay(day(2028, 2, 28), timeZone: utc))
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

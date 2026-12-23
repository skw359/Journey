import CarPlay
import CoreLocation
import XCTest
@testable import Journey

/// What the CarPlay pages say, and which journeys the car lists.
@MainActor
final class CarPlayPageTests: XCTestCase {
    func testTheStartScreenHasOnlyARecordButton() throws {
        var taps = 0
        let screen = CarPlayStartScreen.make(scale: 2) { taps += 1 }
        let items = screen.sections.flatMap(\.items)
        XCTAssertEqual(items.count, 1)
        let row = try XCTUnwrap(items.first as? CPListImageRowItem)
        XCTAssertEqual(row.elements.map(\.accessibilityLabel), ["Record Journey"])
        row.listImageRowHandler?(row, 0) {}
        XCTAssertEqual(taps, 1)
    }

    func testTheLiveCardsUseTheChosenUnits() {
        let miles = live(useMetric: false)
        XCTAssertEqual([miles.distance.value, miles.speed.value, miles.time.value], ["12.0", "55", "1:04:00"])
        XCTAssertEqual([miles.distance.unit, miles.speed.unit], ["MILES", "MPH"])
        let metric = live(useMetric: true)
        XCTAssertEqual([metric.distance.value, metric.speed.value], ["19.3", "89"])
        XCTAssertEqual([metric.distance.unit, metric.speed.unit], ["KM", "KM/H"])
    }

    func testTheLiveCaptionPrefersTheGPSWarning() {
        XCTAssertEqual(live().caption, "I-81")
        XCTAssertEqual(live(place: "").caption, "Recording")
        XCTAssertEqual(live(isWaitingForGPS: true).caption, "Waiting for GPS")
    }

    func testTheCompassRoundsAndWrapsAround() {
        XCTAssertEqual(live(course: 91).heading, 90)
        XCTAssertEqual(live(course: 358).heading, 0)
        XCTAssertNil(live(course: -1).heading)
        XCTAssertEqual(CarPlayCard.directionName(340), "N")
        XCTAssertEqual(CarPlayCard.directionName(225), "SW")
    }

    func testTimeOnlyChangesEachMinute() {
        XCTAssertEqual(CarPlayPage.time(0), "Under 1 min")
        XCTAssertEqual(CarPlayPage.time(59), "Under 1 min")
        XCTAssertEqual(CarPlayPage.time(60), "1 min")
        XCTAssertEqual(CarPlayPage.time(119), "1 min")
    }

    func testTheFinishedPageFollowsTheUpload() {
        let statuses = [FinishedJourney.UploadState.saving, .saved, .notSaved, .failed].map { state in
            CarPlayPage.finished(miles: 5, seconds: 600, averageMph: 30, uploadState: state, useMetric: false)
                .rows.last?.detail
        }
        XCTAssertEqual(statuses, ["Saving…", "Saved", "Not added by the server", "Kept safe, will upload later"])
    }

    func testHeadingNeedsAMovingCar() {
        XCTAssertEqual(heading(course: 0), "North")
        XCTAssertEqual(heading(course: 44), "Northeast")
        XCTAssertEqual(heading(course: 350), "North")
        XCTAssertEqual(heading(course: 90, speed: 0), "—")
        XCTAssertEqual(heading(course: -1), "—")
        XCTAssertEqual(CarPlayPage.trip(location: nil, averageMph: nil, useMetric: false).rows.map(\.detail), ["—", "—"])
    }

    func testRecentListsOnlyDrivesNewestFirst() {
        let journeys = [
            journey("old", mode: "drive", day: 1),
            journey("walk", mode: "foot", day: 5),
            journey("flight", mode: "flight", day: 6),
            journey("unknown", mode: nil, day: 3),
            journey("new", mode: "drive", day: 4)
        ]
        let drives = CarPlayDrive.recent(in: journeys, useMetric: false)
        XCTAssertEqual(drives.map(\.name), ["new", "unknown", "old"])
        XCTAssertTrue(drives[0].detail.hasSuffix("38 mi · 52 min"), drives[0].detail)
    }

    func testRecentStopsAtTenDrives() {
        let journeys = (1...15).map { journey("\($0)", mode: "drive", day: $0) }
        XCTAssertEqual(CarPlayDrive.recent(in: journeys, useMetric: false).count, 10)
    }

    private func live(
        useMetric: Bool = false, place: String = "I-81", isWaitingForGPS: Bool = false, course: Double = 0
    ) -> CarPlayLiveStats {
        CarPlayLiveStats(
            miles: 12, mph: 55, seconds: 3840, location: location(course: course), place: place,
            isWaitingForGPS: isWaitingForGPS, useMetric: useMetric
        )
    }

    private func heading(course: Double, speed: Double = 20) -> String? {
        CarPlayPage.trip(location: location(course: course, speed: speed), averageMph: nil, useMetric: false)
            .rows.first?.detail
    }

    private func location(course: Double, speed: Double = 20) -> CLLocation {
        CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 43, longitude: -76), altitude: 100,
            horizontalAccuracy: 5, verticalAccuracy: 5, course: course, speed: speed, timestamp: .now
        )
    }

    private func journey(_ name: String, mode: String?, day: Int) -> JourneySummary {
        let date = String(format: "2026-12-%02d", day)
        return JourneySummary(
            id: name, name: name, date: date, startTime: "\(date)T15:00:00.000Z", endTime: "\(date)T15:52:00.000Z",
            distance: "38.4", duration: "0h 52m", watchRecorded: false, waypointCount: 0, photoCount: 0,
            coverPhoto: nil, travelMode: mode, avgSpeed: "44", citiesPassed: [], placesPassed: []
        )
    }
}

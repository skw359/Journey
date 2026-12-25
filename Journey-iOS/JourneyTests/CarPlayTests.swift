import CarPlay
import CoreLocation
import MapKit
import XCTest
@testable import Journey

/// What the car's screens say, how they notice taps, and which journeys the car lists.
@MainActor
final class CarPlayTests: XCTestCase {
    func testATapShowsOrHidesTheBar() {
        var detector = CarPlayTapDetector(now: 0)
        XCTAssertTrue(detector.barChanged(isVisible: false, now: 2), "Hiding early is a tap")
        XCTAssertTrue(detector.barChanged(isVisible: true, now: 60), "Showing is a tap")
    }

    func testTheBarMovingByItselfIsNotATap() {
        var detector = CarPlayTapDetector(now: 0)
        XCTAssertFalse(detector.barChanged(isVisible: false, now: 0.01), "Appearing")
        XCTAssertFalse(detector.barChanged(isVisible: true, now: 0.02), "Appearing")
        XCTAssertFalse(detector.barChanged(isVisible: true, now: 3), "No change")
        XCTAssertFalse(detector.barChanged(isVisible: false, now: 5.02), "Hiding after 5 seconds")
        detector.settle(now: 100)
        XCTAssertFalse(detector.barChanged(isVisible: true, now: 100.01), "Coming back to Journey")
        XCTAssertFalse(detector.barChanged(isVisible: false, now: 105.5), "Hiding after 5 seconds")
        XCTAssertTrue(detector.barChanged(isVisible: true, now: 110))
    }

    func testTheStatsUseTheChosenUnits() {
        let miles = live(useMetric: false)
        XCTAssertEqual([miles.distance.value, miles.speed.value, miles.time], ["12.0", "55", "1:04:00"])
        XCTAssertEqual([miles.distance.unit, miles.speed.unit, miles.elevation], ["MILES", "MPH", "328 ft"])
        let metric = live(useMetric: true)
        XCTAssertEqual([metric.distance.value, metric.speed.value], ["19.3", "89"])
        XCTAssertEqual([metric.distance.unit, metric.speed.unit, metric.elevation], ["KM", "KM/H", "100 m"])
    }

    func testTheCaptionPrefersTheGPSWarning() {
        XCTAssertEqual(live().caption, "I-81")
        XCTAssertEqual(live(place: "").caption, "Recording")
        XCTAssertEqual(live(isWaitingForGPS: true).caption, "Waiting for GPS")
        XCTAssertEqual(live(isWaitingForGPS: true).signal, 0)
    }

    func testSignalBarsFollowTheAccuracy() {
        XCTAssertEqual([5, 20, 40, 100, 400, -1].map { CarPlayLiveStats.signal(accuracy: $0) }, [4, 3, 2, 1, 0, 0])
        XCTAssertEqual(CarPlayLiveStats.signal(accuracy: nil), 0)
    }

    func testFullSignalBarsHideAfterTenSecondsUntilTheSignalDrops() {
        var fader = CarPlaySignalFader()
        func isHidden(_ signal: Int, at now: TimeInterval) -> Bool {
            fader.update(signal: signal, now: now)
            return fader.isHidden
        }
        XCTAssertFalse(isHidden(4, at: 0))
        XCTAssertFalse(isHidden(4, at: 9))
        XCTAssertTrue(isHidden(4, at: 10))
        XCTAssertTrue(isHidden(4, at: 60))
        XCTAssertFalse(isHidden(3, at: 61), "Shows again at 3 bars")
        XCTAssertFalse(isHidden(4, at: 62), "Counts from the start again")
        XCTAssertFalse(isHidden(4, at: 71))
        XCTAssertTrue(isHidden(4, at: 72))
    }

    func testHeadingWrapsAroundNorth() {
        XCTAssertEqual([0, 44, 225, 359.8].map(CarPlayLiveStats.headingText), ["0° N", "44° NE", "225° SW", "0° N"])
        XCTAssertTrue(CarPlayCompassView.isAligned(355, with: 0))
        XCTAssertFalse(CarPlayCompassView.isAligned(45, with: 90))
    }

    func testHeadingNeedsAMovingCar() {
        XCTAssertEqual(location(course: 90).travelHeading, 90)
        XCTAssertNil(location(course: 90, speed: 0).travelHeading)
        XCTAssertNil(location(course: -1).travelHeading)
    }

    func testSwipingStopsAtTheEnds() {
        XCTAssertEqual(CarPlayRecordingPage.stats.neighbor(1), .map)
        XCTAssertNil(CarPlayRecordingPage.stats.neighbor(-1))
        XCTAssertNil(CarPlayRecordingPage.compass.neighbor(1))
    }

    func testTheMapKeepsTheCarInTheMiddleAndRenewsInTime() {
        let screen = CGSize(width: 400, height: 240), visible = CGRect(x: 49, y: 0, width: 311, height: 240)
        let car = MKMapPoint(CLLocationCoordinate2D(latitude: 43, longitude: -76))
        let area = CarPlayMapArea.following(car, screen: screen)
        XCTAssertEqual(area.point(for: car).x, 400, accuracy: 0.01)
        XCTAssertEqual(area.point(for: car).y, 240, accuracy: 0.01)
        XCTAssertFalse(area.isOutgrown(by: car, visible: visible))
        let meters = MKMapPointsPerMeterAtLatitude(43)
        XCTAssertFalse(area.isOutgrown(by: MKMapPoint(x: car.x, y: car.y - 100 * meters), visible: visible))
        // The picture's edge would show after 300 meters.
        XCTAssertTrue(area.isOutgrown(by: MKMapPoint(x: car.x, y: car.y - 160 * meters), visible: visible))
    }

    func testTheWholeRouteFitsBesideTheDockAndButtons() {
        let screen = CGSize(width: 400, height: 240), visible = CGRect(x: 49, y: 0, width: 311, height: 240)
        let bounds = MKMapRect(x: 1_000_000, y: 2_000_000, width: 900_000, height: 200_000)
        let area = CarPlayMapArea.wholeRoute(bounds, screen: screen, visible: visible)
        for corner in [MKMapPoint(x: bounds.minX, y: bounds.minY), MKMapPoint(x: bounds.maxX, y: bounds.maxY)] {
            XCTAssertTrue(visible.contains(area.point(for: corner)))
            XCTAssertFalse(area.isOutgrown(by: corner, visible: visible))
        }
    }

    func testDriveTimeOnlyShowsMinutes() {
        XCTAssertEqual([0, 59, 60, 119].map(CarPlayDrive.time), ["Under 1 min", "Under 1 min", "1 min", "1 min"])
    }

    func testTheSummaryFollowsTheUpload() {
        XCTAssertEqual(
            [FinishedJourney.UploadState.saving, .saved, .notSaved, .failed].map(CarPlayFinishedView.status),
            ["Saving…", "Saved", "Not added by the server", "Kept safe, will upload later"]
        )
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
        useMetric: Bool = false, place: String = "I-81", isWaitingForGPS: Bool = false
    ) -> CarPlayLiveStats {
        CarPlayLiveStats(
            miles: 12, mph: 55, seconds: 3840, location: location(course: 0), place: place,
            isWaitingForGPS: isWaitingForGPS, useMetric: useMetric
        )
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

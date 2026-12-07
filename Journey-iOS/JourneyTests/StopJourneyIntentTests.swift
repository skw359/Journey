import XCTest
@testable import Journey

/// What Siri says after Stop Journey, and that stopping with nothing recording changes nothing.
@MainActor
final class StopJourneyIntentTests: XCTestCase {
    func testTheSummaryReadsInMilesOrKilometers() {
        XCTAssertEqual(
            StopJourneyIntent.spokenSummary(miles: 3.24, seconds: 24 * 60 + 10, useMetric: false),
            "3.2 miles in 24 minutes, 10 seconds"
        )
        XCTAssertEqual(
            StopJourneyIntent.spokenSummary(miles: 10, seconds: 3600 + 5 * 60, useMetric: true),
            "16.1 kilometers in 1 hour, 5 minutes"
        )
    }

    func testAShortTripStillGetsASummary() {
        XCTAssertEqual(StopJourneyIntent.spokenSummary(miles: 0, seconds: 8, useMetric: false), "0.0 miles in 8 seconds")
    }

    func testStoppingWithNothingRecordingLeavesNoFinishedTrip() {
        let finisher = JourneyFinisher(locationService: LocationService(), uploadManager: UploadManager())
        XCTAssertNil(finisher.stop())
        XCTAssertNil(finisher.finishedJourney)
    }
}

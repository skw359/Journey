import XCTest
@testable import Journey

/// What Siri says when asked how the recording journey is going.
@MainActor
final class JourneyStatusIntentTests: XCTestCase {
    func testTheStatusIncludesTheAverageSpeedInTheChosenUnits() {
        XCTAssertEqual(
            JourneyStatusIntent.spokenStatus(miles: 3.24, seconds: 24 * 60 + 10, useMetric: false),
            "You've gone 3.2 miles in 24 minutes, 10 seconds, averaging 8 miles per hour."
        )
        XCTAssertEqual(
            JourneyStatusIntent.spokenStatus(miles: 10, seconds: 3600, useMetric: true),
            "You've gone 16.1 kilometers in 1 hour, averaging 16 kilometers per hour."
        )
    }

    func testAJustStartedTripLeavesOutTheAverage() {
        XCTAssertEqual(
            JourneyStatusIntent.spokenStatus(miles: 0.08, seconds: 40, useMetric: false),
            "You've gone 0.1 miles in 40 seconds."
        )
        XCTAssertEqual(
            JourneyStatusIntent.spokenStatus(miles: 0, seconds: 600, useMetric: false),
            "You've gone 0.0 miles in 10 minutes."
        )
    }

    func testNothingRecordingHasNoElapsedTime() {
        XCTAssertEqual(LocationService().elapsedSeconds, 0)
    }
}

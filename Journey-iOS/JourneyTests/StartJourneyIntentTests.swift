import CoreLocation
import XCTest
@testable import Journey

/// When Siri's Start Journey can record right away, when it must open the app first, and when it
/// must refuse.
@MainActor
final class StartJourneyIntentTests: XCTestCase {
    private func readiness(
        paired: Bool = true,
        recording: Bool = false,
        location: CLAuthorizationStatus = .authorizedAlways,
        foreground: Bool = false
    ) -> StartJourneyReadiness {
        StartJourneyReadiness(
            isPaired: paired,
            isRecording: recording,
            locationAuthorization: location,
            isInForeground: foreground
        )
    }

    func testAlwaysLocationStartsWithoutOpeningTheApp() {
        XCTAssertEqual(readiness(location: .authorizedAlways, foreground: false), .ready)
        XCTAssertEqual(readiness(location: .authorizedAlways, foreground: true), .ready)
    }

    func testWhileUsingLocationOpensTheAppFirst() {
        XCTAssertEqual(readiness(location: .authorizedWhenInUse, foreground: false), .needsForeground)
        XCTAssertEqual(readiness(location: .authorizedWhenInUse, foreground: true), .ready)
    }

    func testUnaskedLocationOpensTheAppSoItCanAsk() {
        XCTAssertEqual(readiness(location: .notDetermined, foreground: false), .needsForeground)
        XCTAssertEqual(readiness(location: .notDetermined, foreground: true), .ready)
    }

    func testDeniedOrRestrictedLocationRefusesEvenInTheForeground() {
        for status in [CLAuthorizationStatus.denied, .restricted] {
            XCTAssertEqual(readiness(location: status, foreground: false), .locationDenied)
            XCTAssertEqual(readiness(location: status, foreground: true), .locationDenied)
        }
    }

    func testARecordingJourneyIsNeverStartedTwice() {
        XCTAssertEqual(readiness(recording: true), .alreadyRecording)
        XCTAssertEqual(readiness(recording: true, location: .denied), .alreadyRecording)
        XCTAssertEqual(readiness(recording: true, location: .authorizedWhenInUse), .alreadyRecording)
    }

    func testAnUnpairedAppRefusesBeforeAskingAboutLocation() {
        XCTAssertEqual(readiness(paired: false), .notPaired)
        XCTAssertEqual(readiness(paired: false, location: .notDetermined), .notPaired)
        XCTAssertEqual(readiness(paired: false, location: .denied), .notPaired)
    }
}

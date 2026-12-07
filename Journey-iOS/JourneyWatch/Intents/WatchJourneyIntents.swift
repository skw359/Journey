// Siri and Shortcuts actions that start and end a journey on the watch, the same way the Record
// and End buttons do. Said to the watch they record on the watch; the iPhone app has its own.

import AppIntents
import CoreLocation
import Foundation

struct StartJourneyIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Journey"
    static let description = IntentDescription(
        "Starts recording a new journey on your watch, the same as tapping Record Journey.",
        categoryName: "Recording"
    )

    /// The workout that keeps a trip recording with the wrist down has to start with the app open.
    static let openAppWhenRun = true

    /// How long to wait for GPS, which the Record button also waits for.
    static let fixWait: Duration = .seconds(12)

    @Dependency private var recorder: JourneyRecorder

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if recorder.isRecording {
            return .result(dialog: recorder.isProcessing
                ? "Journey is still saving your last trip. Try again in a moment."
                : "A journey is already recording.")
        }
        guard UserDefaults.standard.bool(forKey: JourneyRecorder.hasSeenWelcomeKey) else {
            throw WatchJourneyError.notSetUp
        }
        switch recorder.locationAuthorization {
        case .denied, .restricted:
            throw WatchJourneyError.locationDenied
        default:
            break
        }

        let deadline = ContinuousClock.now + Self.fixWait
        while !recorder.hasFix, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(250))
        }
        guard recorder.hasFix else { throw WatchJourneyError.noGPS }
        // Someone may have tapped Record while Siri waited.
        guard !recorder.isRecording else { return .result(dialog: "A journey is already recording.") }

        recorder.start()
        return .result(dialog: "Journey started. Recording your route.")
    }
}

struct StopJourneyIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Journey"
    static let description = IntentDescription(
        "Ends the journey recording on your watch and saves it, the same as tapping End.",
        categoryName: "Recording"
    )

    @Dependency private var recorder: JourneyRecorder

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard recorder.isRecording, !recorder.isProcessing else {
            return .result(dialog: "No journey is recording.")
        }
        let summary = Self.spokenSummary(meters: recorder.distance, seconds: recorder.activeTime())
        recorder.end()
        return .result(dialog: "Journey stopped: \(summary). Sending it to your iPhone.")
    }

    /// "3.2 miles in 24 minutes, 10 seconds". The watch shows miles.
    static func spokenSummary(meters: CLLocationDistance, seconds: TimeInterval) -> String {
        let distance = Measurement(value: max(meters, 0) / Units.metersPerMile, unit: UnitLength.miles)
            .formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
        let time = Duration.seconds(Int(max(seconds, 0)))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2))
        return "\(distance) in \(time)"
    }
}

enum WatchJourneyError: Error, CustomLocalizedStringResourceConvertible {
    case notSetUp
    case locationDenied
    case noGPS

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notSetUp:
            "Open Journey on your watch once to finish setting it up."
        case .locationDenied:
            "Journey can't record without location access. Turn on Location for Journey in the Watch app on your iPhone."
        case .noGPS:
            "Journey is still searching for GPS. Try again in a moment, outdoors."
        }
    }
}

struct JourneyWatchShortcuts: AppShortcutsProvider {
    // The same phrases as the iPhone app, so either device answers the same words.
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartJourneyIntent(),
            phrases: [
                "Start \(.applicationName)",
                "Start a \(.applicationName)",
                "Start a journey in \(.applicationName)",
                "Start a journey with \(.applicationName)",
                "Start a new \(.applicationName)",
                "Start recording in \(.applicationName)",
                "Record a \(.applicationName)"
            ],
            shortTitle: "Start Journey",
            systemImageName: "record.circle.fill"
        )
        AppShortcut(
            intent: StopJourneyIntent(),
            phrases: [
                "Stop \(.applicationName)",
                "Stop my \(.applicationName)",
                "Stop the \(.applicationName)",
                "Stop the journey in \(.applicationName)",
                "End my \(.applicationName)",
                "End the \(.applicationName)",
                "Stop recording in \(.applicationName)",
                "Finish my \(.applicationName)"
            ],
            shortTitle: "Stop Journey",
            systemImageName: "stop.circle.fill"
        )
    }
}

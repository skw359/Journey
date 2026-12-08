// Siri and Shortcuts actions that start and end a journey on the watch, the same way the Record
// and End buttons do, and say how the recording trip is going. The iPhone app has its own copies.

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

struct JourneyStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Journey Status"
    static let description = IntentDescription(
        "Says how far the trip recording on your watch has gone, how long it has been recording and its average speed.",
        categoryName: "Recording"
    )

    /// Below this the average speed is mostly GPS noise, so Siri leaves it out.
    static let minMetersForAverage: CLLocationDistance = 160

    @Dependency private var recorder: JourneyRecorder

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard recorder.isRecording, !recorder.isProcessing else {
            return .result(dialog: "No journey is recording.")
        }
        let status = Self.spokenStatus(
            meters: recorder.distance,
            seconds: recorder.activeTime(),
            averageSpeed: recorder.averageSpeed,
            isPaused: recorder.isPaused,
            place: recorder.place.name
        )
        return .result(dialog: "\(status)")
    }

    /// "You've gone 3.2 miles in 24 minutes, 10 seconds, averaging 8 miles per hour. You're near
    /// Austin, TX." The watch shows miles, and its average leaves out time spent stopped.
    static func spokenStatus(
        meters: CLLocationDistance,
        seconds: TimeInterval,
        averageSpeed: CLLocationSpeed,
        isPaused: Bool,
        place: String
    ) -> String {
        var sentences: [String] = []
        if isPaused { sentences.append("Your journey is paused.") }

        let summary = StopJourneyIntent.spokenSummary(meters: meters, seconds: seconds)
        if meters >= minMetersForAverage, averageSpeed > 0 {
            let speed = Measurement(value: averageSpeed * Units.mphPerMetersPerSecond, unit: UnitSpeed.milesPerHour)
                .formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
            sentences.append("You've gone \(summary), averaging \(speed).")
        } else {
            sentences.append("You've gone \(summary).")
        }

        if !place.isEmpty { sentences.append("You're near \(place).") }
        return sentences.joined(separator: " ")
    }
}

enum WatchJourneyError: Error, CustomLocalizedStringResourceConvertible {
    case notSetUp
    case locationDenied
    case noGPS
    case phoneUnreachable
    case phoneNeedsUpdate
    /// The iPhone's own explanation, such as the server being offline.
    case phone(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notSetUp:
            "Open Journey on your watch once to finish setting it up."
        case .locationDenied:
            "Journey can't record without location access. Turn on Location for Journey in the Watch app on your iPhone."
        case .noGPS:
            "Journey is still searching for GPS. Try again in a moment, outdoors."
        case .phoneUnreachable:
            "Your iPhone isn't reachable. Keep it nearby with Bluetooth on, then try again."
        case .phoneNeedsUpdate:
            "Update Journey on your iPhone to use this from your watch."
        case .phone(let message):
            "\(message)"
        }
    }
}

struct JourneyWatchShortcuts: AppShortcutsProvider {
    // The same phrases as the iPhone app, so either device answers the same words. Searching,
    // opening and browsing journeys stay on the iPhone.
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartJourneyIntent(),
            phrases: [
                "Start \(.applicationName)",
                "Start a \(.applicationName)",
                "Start a journey in \(.applicationName)",
                "Start a trip in \(.applicationName)",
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
                "Stop my trip in \(.applicationName)",
                "End my \(.applicationName)",
                "End the \(.applicationName)",
                "Stop recording in \(.applicationName)",
                "Finish my \(.applicationName)"
            ],
            shortTitle: "Stop Journey",
            systemImageName: "stop.circle.fill"
        )
        AppShortcut(
            intent: JourneyStatusIntent(),
            phrases: [
                "How far have I gone in \(.applicationName)",
                "How far have I gone on my \(.applicationName)",
                "How's my \(.applicationName) going",
                "How's my \(.applicationName)",
                "Check my \(.applicationName)",
                "Check my recording in \(.applicationName)",
                "\(.applicationName) status",
                "How long have I been on my \(.applicationName)"
            ],
            shortTitle: "Journey Status",
            systemImageName: "gauge.with.needle"
        )
        AppShortcut(
            intent: GetLastJourneyIntent(),
            phrases: [
                "Summarize my last trip in \(.applicationName)",
                "Summarize my last \(.applicationName)",
                "Tell me about my last \(.applicationName)",
                "Tell me about my last trip in \(.applicationName)",
                "How was my last \(.applicationName)",
                "How far was my last \(.applicationName)",
                "How long was my last \(.applicationName)"
            ],
            shortTitle: "Last Journey",
            systemImageName: "text.bubble"
        )
        AppShortcut(
            intent: RenameLastJourneyIntent(),
            phrases: [
                "Rename my last trip in \(.applicationName)",
                "Rename my last \(.applicationName)",
                "Name my last trip in \(.applicationName)",
                "Name my last \(.applicationName)"
            ],
            shortTitle: "Rename Last Journey",
            systemImageName: "pencil"
        )
        AppShortcut(
            intent: SetLastJourneyTravelModeIntent(),
            phrases: [
                "Mark my last trip as \(\.$mode) in \(.applicationName)",
                "Mark my last \(.applicationName) as \(\.$mode)",
                "Set my last trip to \(\.$mode) in \(.applicationName)",
                "Change my last \(.applicationName) to \(\.$mode)",
                "Change the travel mode of my last \(.applicationName)",
                "Change the travel mode of my last trip in \(.applicationName)"
            ],
            shortTitle: "Set Travel Mode",
            systemImageName: "car.fill"
        )
        AppShortcut(
            intent: JourneyStatisticsIntent(),
            phrases: [
                "Show my travel stats in \(.applicationName)",
                "Get my \(.applicationName) stats",
                "How far have I traveled \(\.$period) in \(.applicationName)",
                "How many trips have I taken \(\.$period) in \(.applicationName)",
                "Show my \(.applicationName) stats for \(\.$period)",
                "Show my travel stats for \(\.$period) in \(.applicationName)"
            ],
            shortTitle: "Travel Statistics",
            systemImageName: "chart.bar.fill"
        )
    }
}

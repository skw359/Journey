// Siri and Shortcuts action that says how the recording journey is going: distance, time and
// average speed, the same numbers the recording screen shows.

import AppIntents
import Foundation

struct JourneyStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Journey Status"
    static let description = IntentDescription(
        "Says how far the recording journey has gone, how long it has been recording and its average speed.",
        categoryName: "Recording"
    )

    /// Reading the numbers needs nothing that only the open app can do.
    static let supportedModes: IntentModes = .background

    /// Below this the average speed is mostly GPS noise, so Siri leaves it out.
    static let minMilesForAverage = 0.1
    static let minSecondsForAverage = 60

    @Dependency private var locationService: LocationService

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard locationService.isRecording else {
            return .result(dialog: "No journey is recording.")
        }
        let status = Self.spokenStatus(
            miles: locationService.distanceMiles,
            seconds: locationService.elapsedSeconds,
            useMetric: UserDefaults.standard.bool(forKey: AppConstants.useMetricUnitsKey)
        )
        return .result(dialog: "\(status)")
    }

    /// "You've gone 3.2 miles in 24 minutes, 10 seconds, averaging 8 miles per hour.", in the
    /// units chosen in Settings.
    static func spokenStatus(miles: Double, seconds: Int, useMetric: Bool) -> String {
        let summary = StopJourneyIntent.spokenSummary(miles: miles, seconds: seconds, useMetric: useMetric)
        guard miles >= minMilesForAverage, seconds >= minSecondsForAverage else {
            return "You've gone \(summary)."
        }
        let mph = miles / (Double(seconds) / 3600)
        let speed = Measurement(
            value: JourneyUnits.speed(fromMph: mph, useMetric: useMetric),
            unit: useMetric ? UnitSpeed.kilometersPerHour : .milesPerHour
        )
        .formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0))))
        return "You've gone \(summary), averaging \(speed)."
    }
}

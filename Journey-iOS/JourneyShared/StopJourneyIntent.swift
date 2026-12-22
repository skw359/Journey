// Stops and saves the recording journey for Siri, Shortcuts and the Start widget, the same way
// the Stop button does. Shared so the widget can name it.

import AppIntents
import Foundation

struct StopJourneyIntent: AppIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Journey"
    static let description = IntentDescription(
        "Stops the journey that's recording and saves it, the same as tapping Stop in the app.",
        categoryName: "Recording"
    )

    /// Stopping needs nothing that only the open app can do.
    static let supportedModes: IntentModes = .background

#if WIDGET_EXTENSION
    // Never runs here: the system performs a LiveActivityIntent in the app's process.
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "")
    }
#else
    @Dependency private var locationService: LocationService
    @Dependency private var journeyFinisher: JourneyFinisher

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard locationService.isRecording else {
            return .result(dialog: "No journey is recording.")
        }
        guard let finished = journeyFinisher.stop() else {
            throw StopJourneyError.couldNotPackage
        }

        let summary = Self.spokenSummary(
            miles: finished.metrics.distanceMiles,
            seconds: finished.metrics.totalSeconds,
            useMetric: UserDefaults.standard.bool(forKey: AppConstants.useMetricUnitsKey)
        )
        return .result(dialog: "Journey stopped: \(summary). Saving it to your server.")
    }

    /// "3.2 miles in 24 minutes, 10 seconds", in the units chosen in Settings.
    static func spokenSummary(miles: Double, seconds: Int, useMetric: Bool) -> String {
        let distance = Measurement(
            value: JourneyUnits.distance(fromMiles: miles, useMetric: useMetric),
            unit: useMetric ? UnitLength.kilometers : .miles
        )
        .formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(1))))
        let time = Duration.seconds(max(seconds, 0))
            .formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2))
        return "\(distance) in \(time)"
    }
#endif
}

enum StopJourneyError: Error, CustomLocalizedStringResourceConvertible {
    case couldNotPackage

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .couldNotPackage:
            "Journey stopped, but couldn't package the trip. It will be saved the next time you open Journey."
        }
    }
}

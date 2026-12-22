// The current recording's start and distance, left in the App Group for the Start widget and control.

import Foundation

nonisolated enum RecordingStatus {
    static let widgetKind = "StartJourney"
    static let controlKind = "RecordJourney"

    private static let startedAtKey = "recordingStartedAt"
    private static let distanceKey = "recordingDistance"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: JourneySnapshot.appGroup) }

    /// Nil when nothing is recording.
    static var startedAt: Date? {
        get { defaults?.object(forKey: startedAtKey) as? Date }
        set { defaults?.set(newValue, forKey: startedAtKey) }
    }

    /// The distance as the widget shows it, in the units chosen in Settings.
    static var distanceText: String? {
        get { defaults?.string(forKey: distanceKey) }
        set { defaults?.set(newValue, forKey: distanceKey) }
    }

    /// "0.1 mi", "5 mi" or "300 mi": tenths only below 10.
    static func formatDistance(miles: Double, useMetric: Bool) -> String {
        let value = useMetric ? miles * 1.609344 : miles
        let number = value.formatted(.number.precision(.fractionLength(value < 10 ? 0...1 : 0...0)))
        return "\(number) \(useMetric ? "km" : "mi")"
    }
}

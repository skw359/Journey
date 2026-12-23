import ActivityKit
import Foundation

nonisolated struct JourneyLiveActivityAttributes: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable {
        var startedAt: Date
        var distanceMiles: Double
        var speedMph: Double
        var pointCount: Int
        /// Only set when there is something to say beyond "recording", such as waiting for GPS.
        var statusText: String?
        /// Optional, so a Live Activity started by an older version still loads.
        var useMetric: Bool?

        var distance: Double { useMetric == true ? distanceMiles * 1.609344 : distanceMiles }
        var distanceUnit: String { useMetric == true ? "km" : "mi" }
        var speed: Int { Int((useMetric == true ? speedMph * 1.609344 : speedMph).rounded()) }
        var speedUnit: String { useMetric == true ? "km/h" : "mph" }
    }

    var journeyName: String
}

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
    }

    var journeyName: String
}

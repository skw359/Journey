// The drives the car lists.

import Foundation

/// One row of the Recent page.
struct CarPlayDrive: Equatable {
    let name: String
    let detail: String

    private static let limit = 10

    /// The latest drives, newest first. The car lists only what relates to driving, so walks, flights
    /// and trains are left out.
    static func recent(in journeys: [JourneySummary], useMetric: Bool) -> [CarPlayDrive] {
        journeys
            .filter { $0.mode == .drive || $0.travelMode == nil }
            .sorted { JourneyCatalog.isOrderedBefore($1, $0) }
            .prefix(limit)
            .map { CarPlayDrive($0, useMetric: useMetric) }
    }

    private init(_ journey: JourneySummary, useMetric: Bool) {
        name = journey.displayName
        detail = [
            journey.startDate?.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()),
            journey.distanceMiles.map { RecordingStatus.formatDistance(miles: $0, useMetric: useMetric) },
            journey.durationSeconds.map { Self.time($0) }
        ].compactMap(\.self).joined(separator: " · ")
    }

    static func time(_ seconds: Int) -> String {
        guard seconds >= 60 else { return "Under 1 min" }
        return Duration.seconds(seconds).formatted(
            .units(allowed: [.hours, .minutes], width: .abbreviated, fractionalPart: .hide(rounded: .down))
        )
    }
}

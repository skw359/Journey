// What each CarPlay page says. Kept apart from the CarPlay templates so tests can check it.

import CoreLocation
import Foundation

struct CarPlayPage: Equatable {
    struct Row: Equatable {
        let title: String
        let detail: String
    }

    enum Button: Equatable {
        case start, done
    }

    var title: String
    var rows: [Row]
    var buttons: [Button] = []
}

extension CarPlayPage {
    static func ready(hasLocation: Bool, place: String) -> CarPlayPage {
        var rows = [Row(title: "Status", detail: hasLocation ? "Ready to record" : "Waiting for GPS")]
        if !place.isEmpty { rows.append(Row(title: "Location", detail: place)) }
        return CarPlayPage(title: "Journey", rows: rows, buttons: [.start])
    }

    static func finished(
        miles: Double, seconds: Int, averageMph: Double, uploadState: FinishedJourney.UploadState, useMetric: Bool
    ) -> CarPlayPage {
        let status = switch uploadState {
        case .saving: "Saving…"
        case .saved: "Saved"
        case .notSaved: "Not added by the server"
        case .failed: "Kept safe, will upload later"
        }
        return CarPlayPage(
            title: "Journey Recorded",
            rows: [
                Row(title: "Distance", detail: RecordingStatus.formatDistance(miles: miles, useMetric: useMetric)),
                Row(title: "Time", detail: time(seconds)),
                Row(title: "Average Speed", detail: speed(averageMph, useMetric: useMetric)),
                Row(title: "Status", detail: status)
            ],
            buttons: [.start, .done]
        )
    }

    /// `averageMph` is nil when nothing is recording.
    static func trip(location: CLLocation?, averageMph: Double?, useMetric: Bool) -> CarPlayPage {
        var rows = [Row(title: "Heading", detail: location.flatMap { heading($0) } ?? "—")]
        if let location, location.verticalAccuracy >= 0 {
            let value = JourneyUnits.elevation(fromMeters: location.altitude, useMetric: useMetric)
            let number = value.formatted(.number.precision(.fractionLength(0)))
            rows.append(Row(title: "Elevation", detail: "\(number) \(JourneyUnits.elevationUnit(useMetric: useMetric))"))
        } else {
            rows.append(Row(title: "Elevation", detail: "—"))
        }
        if let averageMph {
            rows.append(Row(title: "Average Speed", detail: speed(averageMph, useMetric: useMetric)))
        }
        return CarPlayPage(title: "Trip", rows: rows)
    }

    static func time(_ seconds: Int) -> String {
        guard seconds >= 60 else { return "Under 1 min" }
        return Duration.seconds(seconds).formatted(
            .units(allowed: [.hours, .minutes], width: .abbreviated, fractionalPart: .hide(rounded: .down))
        )
    }

    private static func speed(_ mph: Double, useMetric: Bool) -> String {
        let value = JourneyUnits.speed(fromMph: mph, useMetric: useMetric)
        return "\(Int(value.rounded())) \(JourneyUnits.speedUnit(useMetric: useMetric))"
    }

    private static func heading(_ location: CLLocation) -> String? {
        guard let heading = location.travelHeading else { return nil }
        let names = ["North", "Northeast", "East", "Southeast", "South", "Southwest", "West", "Northwest"]
        return names[Int((heading / 45).rounded()) % 8]
    }
}

/// One row of the Recent page.
struct CarPlayDrive: Equatable {
    let name: String
    let detail: String

    private static let limit = 10

    /// The latest drives, newest first. Apple allows driving task apps to show only what relates to
    /// driving, so walks, flights and trains are left out.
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
            journey.durationSeconds.map { CarPlayPage.time($0) }
        ].compactMap(\.self).joined(separator: " · ")
    }
}

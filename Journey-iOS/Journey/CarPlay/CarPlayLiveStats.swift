// What the car's recording pages show, in the units the user chose.

import CoreLocation

struct CarPlayLiveStats: Equatable {
    struct Stat: Equatable {
        let value: String
        let unit: String
    }

    let distance: Stat
    let speed: Stat
    let time: String
    let elevation: String
    /// The road and town, or what the driver should know instead.
    let caption: String
    /// GPS signal, from 0 to 4 bars.
    let signal: Int

    init(
        miles: Double, mph: Double, seconds: Int, location: CLLocation?, place: String, isWaitingForGPS: Bool,
        useMetric: Bool
    ) {
        distance = Self.distance(miles: miles, useMetric: useMetric)
        speed = Self.speed(mph: mph, useMetric: useMetric)
        time = DurationFormatter.format(seconds)
        let elevationUnit = JourneyUnits.elevationUnit(useMetric: useMetric)
        if let location, location.verticalAccuracy >= 0 {
            let value = JourneyUnits.elevation(fromMeters: location.altitude, useMetric: useMetric)
            elevation = "\(Int(value.rounded()).formatted()) \(elevationUnit)"
        } else {
            elevation = "— \(elevationUnit)"
        }
        caption = isWaitingForGPS ? "Waiting for GPS" : (place.isEmpty ? "Recording" : place)
        signal = isWaitingForGPS ? 0 : Self.signal(accuracy: location?.horizontalAccuracy)
    }

    static func distance(miles: Double, useMetric: Bool) -> Stat {
        let distance = JourneyUnits.distance(fromMiles: miles, useMetric: useMetric)
        return Stat(
            value: distance.formatted(.number.precision(.fractionLength(distance < 100 ? 1 : 0))),
            unit: useMetric ? "KM" : "MILES"
        )
    }

    static func speed(mph: Double, useMetric: Bool) -> Stat {
        Stat(
            value: "\(Int(JourneyUnits.speed(fromMph: mph, useMetric: useMetric).rounded()))",
            unit: useMetric ? "KM/H" : "MPH"
        )
    }

    /// The same steps as the watch: 50, 100, 150 and 500 feet.
    static func signal(accuracy meters: CLLocationAccuracy?) -> Int {
        guard let meters, meters > 0 else { return 0 }
        switch meters * 3.28084 {
        case ..<50: return 4
        case ..<100: return 3
        case ..<150: return 2
        case ...500: return 1
        default: return 0
        }
    }

    static func headingText(_ heading: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        return "\(Int(heading.rounded()) % 360)° \(names[Int((heading / 45).rounded()) % 8])"
    }
}

/// Hides the signal bars once they have stayed full for a while, until the signal drops.
struct CarPlaySignalFader {
    static let fullBars = 4
    private static let delay: TimeInterval = 10

    private var fullSince: TimeInterval?
    private(set) var isHidden = false

    mutating func update(signal: Int, now: TimeInterval) {
        guard signal >= Self.fullBars else {
            fullSince = nil
            isHidden = false
            return
        }
        let since = fullSince ?? now
        fullSince = since
        isHidden = now - since >= Self.delay
    }
}

extension CLLocation {
    /// The direction of travel. GPS only knows it while moving.
    var travelHeading: CLLocationDirection? { course >= 0 && speed > 1 ? course : nil }
}

import Foundation
import MapKit

// Same zones as server/utils/shares.js, so a video hides what a shared link hides.
struct HiddenEnds {
    private static let metersPerDegree = 111_320.0

    private let zones: [(center: MKMapPoint, meters: Double)]

    init(route: [CLLocationCoordinate2D], meters: Double) {
        guard meters > 0, let first = route.first, let last = route.last else {
            zones = []
            return
        }
        zones = [first, last].map { Self.zone(around: $0, meters: meters) }
    }

    func hides(_ coordinate: CLLocationCoordinate2D) -> Bool {
        let point = MKMapPoint(coordinate)
        return zones.contains { $0.center.distance(to: point) <= $0.meters }
    }

    func allows(_ photo: JourneyPhoto) -> Bool {
        if zones.isEmpty { return true }
        if let location = photo.location {
            return !hides(CLLocationCoordinate2D(latitude: location.lat, longitude: location.lon))
        }
        // Timed but not placeable on the route: perhaps taken at home.
        return photo.takenAt == nil
    }

    // Centred on a grid cell, not the endpoint: a circle around the endpoint would point straight at it.
    private static func zone(around end: CLLocationCoordinate2D, meters: Double) -> (center: MKMapPoint, meters: Double) {
        let latStep = meters / metersPerDegree
        let lat = ((end.latitude / latStep).rounded(.down) + 0.5) * latStep
        let lonStep = latStep / max(cos(lat * .pi / 180), 0.01)
        let lon = ((end.longitude / lonStep).rounded(.down) + 0.5) * lonStep
        let center = MKMapPoint(CLLocationCoordinate2D(latitude: lat, longitude: lon))
        return (center, meters * (1 + 0.5.squareRoot()))
    }
}

extension ReplayTimeline {
    convenience init?(detail: JourneyDetail, hiding ends: HiddenEnds) {
        let route = detail.routeCoordinates
        let kept = route.indices.filter { !ends.hides(route[$0]) }
        guard let first = kept.first, let last = kept.last, kept.count >= 2 else { return nil }

        func keep<Value>(_ series: [Value]?) -> [Value] {
            guard let series, series.count == route.count else { return [] }
            return kept.map { series[$0] }
        }
        func time(at index: Int) -> Date? {
            guard let start = detail.startDate, let end = detail.endDate else { return nil }
            return start.addingTimeInterval(end.timeIntervalSince(start) * Double(index) / Double(route.count - 1))
        }
        self.init(
            coordinates: kept.map { route[$0] },
            timesMs: keep(detail.profileTimeMs),
            distancesMi: keep(detail.profileDistMi),
            elevationsM: keep(detail.profileElevM),
            speedsMph: keep(detail.profileSpeedMph),
            start: time(at: first),
            end: time(at: last)
        )
    }
}

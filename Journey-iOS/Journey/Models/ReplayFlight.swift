// Where the 3D replay's camera looks from as it flies behind the marker.

import Foundation
import MapKit

// Degrees clockwise from north; keep in step with buildHeadings in client/src/utils/replay.js.
struct ReplayHeadings {
    static let step: TimeInterval = 0.1
    private static let reachSteps = 12
    private static let blurSteps = 12
    private static let mostTurnPerStep = 9.0
    private static let mapPointsPerMercatorMeter = MKMapSize.world.width / 40_075_016.686

    private let headings: [Double]

    init(timeline: ReplayTimeline) {
        let steps = Int((timeline.duration / Self.step).rounded(.up))
        let places = (0...steps).map {
            timeline.sample(at: min(timeline.duration, Double($0) * Self.step)).point
        }
        self.init(places: places, lineLength: timeline.lineLength, mostTurnPerStep: Self.mostTurnPerStep)
    }

    // `places` are one step apart.
    init(places: [MKMapPoint], lineLength: Double, mostTurnPerStep: Double) {
        let steps = places.count - 1
        let perStep = lineLength / Double(steps)
        let leastMove = max(Self.mapPointsPerMercatorMeter, perStep * Double(Self.reachSteps) * 0.25)

        // Tracks that keep circling are read over longer stretches.
        var headings: [Double] = []
        var reach = Self.reachSteps
        while reach < steps {
            headings = Self.smoothed(places, reach: reach, leastMove: leastMove)
            if zip(headings.dropFirst(), headings).allSatisfy({ abs($0 - $1) <= mostTurnPerStep }) { break }
            reach *= 2
        }
        self.headings = headings
    }

    func heading(at elapsed: TimeInterval) -> Double {
        let last = headings.count - 1
        let place = min(Double(last), max(0, elapsed / Self.step))
        let i = min(last - 1, Int(place))
        return headings[i] + (headings[i + 1] - headings[i]) * (place - Double(i))
    }

    static func shortestTurn(from: Double, to: Double) -> Double {
        (to - from).remainder(dividingBy: 360)
    }

    // Stops hold the last heading.
    private static func smoothed(_ places: [MKMapPoint], reach: Int, leastMove: Double) -> [Double] {
        let last = places.count - 1
        var headings: [Double] = []
        var heading: Double?
        for i in 0...last {
            let a = places[max(0, i - reach)]
            let b = places[min(last, i + reach)]
            if hypot(b.x - a.x, b.y - a.y) >= leastMove {
                let next = atan2(b.x - a.x, a.y - b.y) * 180 / .pi
                if let current = heading {
                    // Unwrapped, so turning past north doesn't spin the long way round.
                    heading = current + shortestTurn(from: current, to: next)
                } else {
                    heading = next
                    headings = Array(repeating: next, count: i)
                }
            }
            headings.append(heading ?? 0)
        }
        return blurred(blurred(headings))
    }

    private static func blurred(_ values: [Double]) -> [Double] {
        let last = values.count - 1
        return values.indices.map { i in
            var sum = 0.0
            for j in (i - blurSteps)...(i + blurSteps) { sum += values[min(last, max(0, j))] }
            return sum / Double(blurSteps * 2 + 1)
        }
    }
}

struct ReplayFlightCamera {
    static let followPitch = 60.0
    static let overviewPitch = 45.0
    // The camera stays about this many seconds of travel away.
    private static let travelSecondsAway = 9.0
    private static let closestMeters = 900.0
    private static let moveLag: TimeInterval = 0.22
    private static let turnLag: TimeInterval = 0.45
    // MapKit's angle of view from top to bottom; measured, not documented.
    private static let viewAngle = 30.0 * Double.pi / 180

    var center: MKMapPoint
    var meters: Double
    var pitch: Double
    var heading: Double

    init(center: MKMapPoint, meters: Double, pitch: Double, heading: Double) {
        self.center = center
        self.meters = meters
        self.pitch = pitch
        self.heading = heading
    }

    init(_ camera: MKMapCamera) {
        self.init(
            center: MKMapPoint(camera.centerCoordinate),
            meters: max(1, camera.centerCoordinateDistance),
            pitch: Double(camera.pitch),
            heading: camera.heading
        )
    }

    init(following sample: ReplaySample, in timeline: ReplayTimeline, drop: Double) {
        self.init(
            behind: sample.point,
            heading: timeline.headings.heading(at: sample.elapsed),
            meters: Self.followMeters(in: timeline, at: sample.point),
            drop: drop
        )
    }

    // `drop` is how far below the middle of the view the marker sits, as a share of the view's height.
    init(behind point: MKMapPoint, heading: Double, meters: Double, drop: Double) {
        let pitch = Self.followPitch * .pi / 180
        let below = atan(drop * 2 * tan(Self.viewAngle / 2))
        let ahead = meters * (sin(pitch) - cos(pitch) * tan(pitch - below))
            * MKMapPointsPerMeterAtLatitude(point.coordinate.latitude)
        let direction = heading * .pi / 180
        self.init(
            center: MKMapPoint(x: point.x + ahead * sin(direction), y: point.y - ahead * cos(direction)),
            meters: meters,
            pitch: Self.followPitch,
            heading: heading
        )
    }

    // `share` is how much of the view's width and height the area may fill.
    init(fitting meters: CGSize, around center: MKMapPoint, into share: CGSize, aspect: Double) {
        let viewHeight = max(meters.height / share.height, meters.width / share.width / aspect)
        self.init(
            center: center,
            meters: max(Self.closestMeters, viewHeight / 2 / tan(Self.viewAngle / 2)),
            pitch: Self.overviewPitch,
            heading: 0
        )
    }

    static func followMeters(in timeline: ReplayTimeline, at point: MKMapPoint, secondsAway: TimeInterval = travelSecondsAway) -> Double {
        let pointsPerMeter = MKMapPointsPerMeterAtLatitude(point.coordinate.latitude)
        let pace = timeline.lineLength / pointsPerMeter / timeline.duration
        return max(closestMeters, pace * secondsAway)
    }

    var mapCamera: MKMapCamera {
        let turned = heading.truncatingRemainder(dividingBy: 360)
        return MKMapCamera(
            lookingAtCenter: center.coordinate,
            fromDistance: meters,
            pitch: CGFloat(pitch),
            heading: turned < 0 ? turned + 360 : turned
        )
    }

    func blended(with other: ReplayFlightCamera, share: Double) -> ReplayFlightCamera {
        let blend = meters * pow(other.meters / meters, share)
        // Moving in step with the zoom keeps the route in view on the way out.
        let move = abs(other.meters - meters) > 1 ? (blend - meters) / (other.meters - meters) : share
        return ReplayFlightCamera(
            center: MKMapPoint(
                x: center.x + (other.center.x - center.x) * move,
                y: center.y + (other.center.y - center.y) * move
            ),
            meters: blend,
            pitch: pitch + (other.pitch - pitch) * share,
            heading: heading + ReplayHeadings.shortestTurn(from: heading, to: other.heading) * share
        )
    }

    func eased(toward target: ReplayFlightCamera, over wait: TimeInterval) -> ReplayFlightCamera {
        let move = 1 - exp(-wait / Self.moveLag)
        let turn = 1 - exp(-wait / Self.turnLag)
        return ReplayFlightCamera(
            center: MKMapPoint(
                x: center.x + (target.center.x - center.x) * move,
                y: center.y + (target.center.y - center.y) * move
            ),
            meters: meters * pow(target.meters / meters, turn),
            pitch: pitch + (target.pitch - pitch) * turn,
            heading: heading + ReplayHeadings.shortestTurn(from: heading, to: target.heading) * turn
        )
    }
}

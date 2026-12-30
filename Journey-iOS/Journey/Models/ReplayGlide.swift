import Foundation
import MapKit

// The route as a video shows it: steady pace, no GPS jumps or jitter. Stats still come from the timeline.
struct ReplayGlide {
    private static let step: TimeInterval = 1.0 / 60
    private static let routeSteps = 3000
    // How far the pace may stray from the average, so stops and gaps don't lurch.
    private static let slowest = 0.6
    private static let fastest = 1.6
    private static let paceBlur: TimeInterval = 0.6
    private static let cameraBlur: TimeInterval = 0.4
    private static let easeIn: TimeInterval = 1
    private static let mostTurnPerStep = 4.0

    let points: [MKMapPoint]
    let travel: TimeInterval
    private let headings: ReplayHeadings
    private let lengths: [Double]
    private let elapsedTimes: [TimeInterval]
    private let travelled: [Double]
    private let cameraPoints: [MKMapPoint]

    // `blurMeters` is how much of the route's fine detail to smooth away.
    init(timeline: ReplayTimeline, travel: TimeInterval, blurMeters: Double) {
        self.travel = travel
        let kept = Self.withoutHiccups(timeline)
        let route = Self.evenlySpaced(kept.points, elapsed: kept.elapsed)
        let length = Self.cumulativeLengths(kept.points).last ?? 0
        let perMeter = MKMapPointsPerMeterAtLatitude(timeline.points[0].coordinate.latitude)
        let blur = length > 0 ? blurMeters * perMeter / (length / Double(route.points.count - 1)) : 0
        let points = Self.blurred(route.points, sigma: blur, pinned: true)
        let lengths = Self.cumulativeLengths(points)

        let travelled = Self.pace(lengths: lengths, elapsed: route.elapsed, travel: travel)
        let places = travelled.map { Self.point(at: $0, on: points, lengths: lengths) }
        self.points = points
        self.lengths = lengths
        elapsedTimes = route.elapsed
        self.travelled = travelled
        cameraPoints = Self.blurred(places, sigma: Self.cameraBlur / Self.step, pinned: false)

        let turns = Int((travel / ReplayHeadings.step).rounded(.up))
        headings = ReplayHeadings(
            places: (0...turns).map { i in
                places[min(places.count - 1, Int((Double(i) * ReplayHeadings.step / Self.step).rounded()))]
            },
            lineLength: lengths[lengths.count - 1],
            mostTurnPerStep: Self.mostTurnPerStep
        )
    }

    func point(at time: TimeInterval) -> MKMapPoint {
        Self.point(at: covered(at: time), on: points, lengths: lengths)
    }

    func lineFraction(at time: TimeInterval) -> Double {
        let length = lengths[lengths.count - 1]
        return length > 0 ? covered(at: time) / length : 0
    }

    func cameraPoint(at time: TimeInterval) -> MKMapPoint {
        let (i, f) = place(of: time)
        return Self.mix(cameraPoints[i], cameraPoints[i + 1], f)
    }

    func heading(at time: TimeInterval) -> Double {
        headings.heading(at: min(travel, max(0, time)))
    }

    // Where in the real replay the marker is.
    func elapsed(at time: TimeInterval) -> TimeInterval {
        let (i, f) = ReplayTimeline.locate(covered(at: time), in: lengths)
        return ReplayTimeline.mix(elapsedTimes[i], elapsedTimes[i + 1], f)
    }

    func time(ofElapsed elapsed: TimeInterval) -> TimeInterval {
        let (i, f) = ReplayTimeline.locate(elapsed, in: elapsedTimes)
        let (j, g) = ReplayTimeline.locate(ReplayTimeline.mix(lengths[i], lengths[i + 1], f), in: travelled)
        return min(travel, (Double(j) + g) * travel / Double(travelled.count - 1))
    }

    private func covered(at time: TimeInterval) -> Double {
        let (i, f) = place(of: time)
        return ReplayTimeline.mix(travelled[i], travelled[i + 1], f)
    }

    private func place(of time: TimeInterval) -> (index: Int, fraction: Double) {
        let last = travelled.count - 1
        let place = min(1, max(0, time / travel)) * Double(last)
        let i = min(last - 1, Int(place))
        return (i, place - Double(i))
    }

    // Leaves out wandering at stops, and single points that jump away and straight back.
    private static func withoutHiccups(_ timeline: ReplayTimeline) -> (points: [MKMapPoint], elapsed: [TimeInterval]) {
        let points = timeline.points
        var dropped = Set<Int>()
        for stop in timeline.stops where stop.last - stop.first > 1 {
            dropped.formUnion(stop.first + 1..<stop.last)
        }
        let steps = zip(points.dropFirst(), points).map { hypot($0.x - $1.x, $0.y - $1.y) }
        let far = steps.sorted()[steps.count / 2] * 4
        var before = 0
        for i in points.indices.dropFirst().dropLast() where !dropped.contains(i) {
            let out = hypot(points[i].x - points[before].x, points[i].y - points[before].y)
            let back = steps[i]
            let across = hypot(points[i + 1].x - points[before].x, points[i + 1].y - points[before].y)
            if out > far, back > far, across < min(out, back) / 2 {
                dropped.insert(i)
            } else {
                before = i
            }
        }
        let kept = points.indices.filter { !dropped.contains($0) }
        return (kept.map { points[$0] }, kept.map { timeline.elapsedTimes[$0] })
    }

    private static func evenlySpaced(_ points: [MKMapPoint], elapsed: [TimeInterval]) -> (points: [MKMapPoint], elapsed: [TimeInterval]) {
        let lengths = cumulativeLengths(points)
        let length = lengths[lengths.count - 1]
        var spaced: [MKMapPoint] = []
        var times: [TimeInterval] = []
        for k in 0...routeSteps {
            let (i, f) = ReplayTimeline.locate(length * Double(k) / Double(routeSteps), in: lengths)
            spaced.append(mix(points[i], points[i + 1], f))
            times.append(ReplayTimeline.mix(elapsed[i], elapsed[i + 1], f))
        }
        times[routeSteps] = elapsed[elapsed.count - 1]
        return (spaced, times)
    }

    // Distance covered at every step of the video.
    private static func pace(lengths: [Double], elapsed: [TimeInterval], travel: TimeInterval) -> [Double] {
        let count = Int((travel / step).rounded())
        let length = lengths[lengths.count - 1]
        guard length > 0 else { return Array(repeating: 0, count: count + 1) }

        let average = length / max(elapsed[elapsed.count - 1] - elapsed[0], .ulpOfOne)
        var times = [0.0]
        for i in 1..<lengths.count {
            let distance = lengths[i] - lengths[i - 1]
            let wait = min(distance / (average * slowest), max(distance / (average * fastest), elapsed[i] - elapsed[i - 1]))
            times.append(times[i - 1] + wait)
        }
        let total = times[times.count - 1]
        let raw = (0...count).map { k in
            let (i, f) = ReplayTimeline.locate(total * Double(k) / Double(count), in: times)
            return ReplayTimeline.mix(lengths[i], lengths[i + 1], f)
        }
        let steady = blurred(raw, sigma: paceBlur / step) { 2 * $0 - $1 }
        return (0...count).map { k in
            let place = eased(Double(k) / Double(count), over: easeIn / travel) * Double(count)
            let i = min(count - 1, Int(place))
            return ReplayTimeline.mix(steady[i], steady[i + 1], place - Double(i))
        }
    }

    // Sets off and arrives gently; `ramp` is the share of the time each takes.
    private static func eased(_ share: Double, over ramp: Double) -> Double {
        let whole = 1 - ramp
        if share < ramp { return share * share / (2 * ramp) / whole }
        if share > 1 - ramp { return 1 - (1 - share) * (1 - share) / (2 * ramp) / whole }
        return (share - ramp / 2) / whole
    }

    private static func cumulativeLengths(_ points: [MKMapPoint]) -> [Double] {
        var lengths = [0.0]
        for i in 1..<points.count {
            lengths.append(lengths[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y))
        }
        return lengths
    }

    private static func point(at length: Double, on points: [MKMapPoint], lengths: [Double]) -> MKMapPoint {
        let (i, f) = ReplayTimeline.locate(length, in: lengths)
        return mix(points[i], points[i + 1], f)
    }

    private static func blurred(_ points: [MKMapPoint], sigma: Double, pinned: Bool) -> [MKMapPoint] {
        let beyond: (Double, Double) -> Double = pinned ? { 2 * $0 - $1 } : { end, _ in end }
        let xs = blurred(points.map(\.x), sigma: sigma, beyond: beyond)
        let ys = blurred(points.map(\.y), sigma: sigma, beyond: beyond)
        return zip(xs, ys).map { MKMapPoint(x: $0, y: $1) }
    }

    // Gaussian blur. `beyond` makes up values past an end from the end's value and the mirrored one.
    private static func blurred(_ values: [Double], sigma: Double, beyond: (Double, Double) -> Double) -> [Double] {
        let last = values.count - 1
        let reach = min(last, Int((sigma * 3).rounded(.up)))
        guard sigma > 0, reach > 0 else { return values }
        let weights = (-reach...reach).map { exp(-Double($0 * $0) / (2 * sigma * sigma)) }
        let total = weights.reduce(0, +)
        let padded = (1...reach).reversed().map { beyond(values[0], values[$0]) }
            + values
            + (1...reach).map { beyond(values[last], values[last - $0]) }
        return values.indices.map { i in
            var sum = 0.0
            for j in weights.indices { sum += padded[i + j] * weights[j] }
            return sum / total
        }
    }

    private static func mix(_ a: MKMapPoint, _ b: MKMapPoint, _ f: Double) -> MKMapPoint {
        MKMapPoint(x: ReplayTimeline.mix(a.x, b.x, f), y: ReplayTimeline.mix(a.y, b.y, f))
    }
}

// Turns a journey into a 30 to 60 second replay; keep in step with client/src/utils/replay.js.

import Foundation
import MapKit

struct ReplaySample {
    let elapsed: TimeInterval
    let point: MKMapPoint
    let time: TimeInterval
    let miles: Double
    let elevationMeters: Double?
    let speedMph: Double?
    let lineFraction: Double
}

struct ReplayMoment: Equatable, Identifiable {
    let elapsed: TimeInterval
    var photos: [JourneyPhoto]

    var id: String { photos.first?.id ?? "" }
}

final class ReplayTimeline {
    private static let shortestReplay: TimeInterval = 30
    private static let longestReplay: TimeInterval = 60
    private static let fullLengthMoving: TimeInterval = 2 * 3600

    private static let stopRadiusMeters = 40.0
    private static let shortestStop: TimeInterval = 60
    private static let shortestGap: TimeInterval = 120
    private static let gapMedianRatio = 10.0
    // Shares of the moving time: the most one stop or gap may take, and all of them together.
    private static let idleShare = 0.02
    private static let idleTotalShare = 0.25

    // Same grace the server gives photos taken just before or after the recording.
    private static let photoGrace: TimeInterval = 10 * 60
    private static let photoReachMeters = 1600.0
    private static let photoGroupSpan: TimeInterval = 1.5

    let points: [MKMapPoint]
    let duration: TimeInterval
    let hasClock: Bool
    let lineLength: Double
    private let times: [TimeInterval]
    let elapsedTimes: [TimeInterval]
    private let miles: [Double]
    private let lineFractions: [Double]
    private let elevations: [Double?]
    private let speeds: [Double?]
    private(set) lazy var headings = ReplayHeadings(timeline: self)

    var hasElevation: Bool { !elevations.isEmpty }
    var hasSpeed: Bool { !speeds.isEmpty }

    convenience init?(detail: JourneyDetail) {
        self.init(
            coordinates: detail.routeCoordinates,
            timesMs: detail.profileTimeMs ?? [],
            distancesMi: detail.profileDistMi ?? [],
            elevationsM: detail.profileElevM ?? [],
            speedsMph: (detail.profileSpeedMph ?? []).map { $0 },
            start: detail.startDate,
            end: detail.endDate
        )
    }

    init?(
        coordinates: [CLLocationCoordinate2D],
        timesMs: [Double] = [],
        distancesMi: [Double] = [],
        elevationsM: [Double?] = [],
        speedsMph: [Double?] = [],
        start: Date? = nil,
        end: Date? = nil
    ) {
        let count = coordinates.count
        guard count >= 2 else { return nil }

        let points = coordinates.map { MKMapPoint($0) }
        let clock = ReplayTimeline.pointTimes(count: count, timesMs: timesMs, start: start, end: end)
        let replay = ReplayTimeline.replayTimes(points: points, times: clock.times)

        var lengths = [0.0]
        for i in 1..<count {
            lengths.append(lengths[i - 1] + hypot(points[i].x - points[i - 1].x, points[i].y - points[i - 1].y))
        }
        let length = lengths[count - 1]

        self.points = points
        self.times = clock.times
        self.hasClock = clock.isReal
        self.elapsedTimes = replay.elapsed
        self.duration = replay.duration
        self.miles = ReplayTimeline.cumulativeMiles(points: points, distancesMi: distancesMi)
        self.lineLength = length
        self.lineFractions = length > 0 ? lengths.map { $0 / length } : lengths
        self.elevations = ReplayTimeline.usable(elevationsM, count: count)
        self.speeds = ReplayTimeline.usable(speedsMph, count: count)
    }

    var stops: [(first: Int, last: Int)] {
        Self.idleSpans(points: points, times: times).filter {
            points[$0.first].distance(to: points[$0.last]) <= Self.stopRadiusMeters
        }
    }

    func sample(at elapsed: TimeInterval) -> ReplaySample {
        let (i, f) = Self.locate(elapsed, in: elapsedTimes)
        return ReplaySample(
            elapsed: elapsed,
            point: MKMapPoint(
                x: Self.mix(points[i].x, points[i + 1].x, f),
                y: Self.mix(points[i].y, points[i + 1].y, f)
            ),
            time: Self.mix(times[i], times[i + 1], f),
            miles: Self.mix(miles[i], miles[i + 1], f) - miles[0],
            elevationMeters: Self.reading(elevations, i, f),
            speedMph: Self.reading(speeds, i, f),
            lineFraction: Self.mix(lineFractions[i], lineFractions[i + 1], f)
        )
    }

    func elapsed(atTime time: TimeInterval) -> TimeInterval {
        let (i, f) = Self.locate(time, in: times)
        return Self.mix(elapsedTimes[i], elapsedTimes[i + 1], f)
    }

    // Photos taken close together share one moment.
    func moments(for photos: [JourneyPhoto]) -> [ReplayMoment] {
        var placed: [(photo: JourneyPhoto, elapsed: TimeInterval)] = []
        for photo in photos where photo.isViewable {
            if let place = replayPosition(of: photo) { placed.append((photo: photo, elapsed: place)) }
        }
        placed.sort { $0.elapsed < $1.elapsed }

        var moments: [ReplayMoment] = []
        for item in placed {
            if let last = moments.last, item.elapsed - last.elapsed < Self.photoGroupSpan {
                moments[moments.count - 1].photos.append(item.photo)
            } else {
                moments.append(ReplayMoment(elapsed: item.elapsed, photos: [item.photo]))
            }
        }
        return moments
    }

    private func replayPosition(of photo: JourneyPhoto) -> TimeInterval? {
        if hasClock, let taken = photo.takenDate?.timeIntervalSince1970,
           taken >= times[0] - Self.photoGrace, taken <= times[times.count - 1] + Self.photoGrace {
            return elapsed(atTime: taken)
        }
        guard let location = photo.location else { return nil }
        let place = MKMapPoint(CLLocationCoordinate2D(latitude: location.lat, longitude: location.lon))
        var nearest: Int?
        var best = Self.photoReachMeters
        for (i, point) in points.enumerated() {
            let meters = point.distance(to: place)
            if meters < best {
                best = meters
                nearest = i
            }
        }
        return nearest.map { elapsedTimes[$0] }
    }

    private static func pointTimes(count: Int, timesMs: [Double], start: Date?, end: Date?) -> (times: [TimeInterval], isReal: Bool) {
        if timesMs.count == count, timesMs.allSatisfy(\.isFinite) {
            var times = timesMs.map { $0 / 1000 }
            for i in 1..<count { times[i] = max(times[i], times[i - 1]) }
            if times[count - 1] > times[0] { return (times, true) }
        }
        var from: TimeInterval = 0
        var span = Double(count - 1)
        var isReal = false
        if let start, let end, end > start {
            from = start.timeIntervalSince1970
            span = end.timeIntervalSince(start)
            isReal = true
        }
        return ((0..<count).map { from + span * Double($0) / Double(count - 1) }, isReal)
    }

    // Stretches where nothing happens, as first and last point indices.
    private static func idleSpans(points: [MKMapPoint], times: [TimeInterval]) -> [(first: Int, last: Int)] {
        let steps = zip(times.dropFirst(), times).map { $0 - $1 }.sorted()
        let gap = max(shortestGap, steps[steps.count / 2] * gapMedianRatio)
        var spans: [(first: Int, last: Int)] = []
        var i = 0
        while i < points.count - 1 {
            var j = i
            while j + 1 < points.count, points[i].distance(to: points[j + 1]) <= stopRadiusMeters { j += 1 }
            if times[j] - times[i] >= shortestStop {
                spans.append((first: i, last: j))
                i = j
                continue
            }
            if times[i + 1] - times[i] > gap { spans.append((first: i, last: i + 1)) }
            i += 1
        }
        return spans
    }

    private static func replayTimes(points: [MKMapPoint], times: [TimeInterval]) -> (elapsed: [TimeInterval], duration: TimeInterval) {
        let count = points.count
        let total = times[count - 1] - times[0]
        let spans = idleSpans(points: points, times: times)
        let idle = spans.map { times[$0.last] - times[$0.first] }
        let moving = total - idle.reduce(0, +)

        var factors = Array(repeating: 1.0, count: count - 1)
        if moving > 0, !spans.isEmpty {
            let capped = idle.map { min($0, moving * idleShare) }
            let fit = min(1, moving * idleTotalShare / capped.reduce(0, +))
            for (s, span) in spans.enumerated() {
                for i in span.first..<span.last { factors[i] = capped[s] * fit / idle[s] }
            }
        }

        let length = moving > 0 ? moving : total
        let duration = mix(shortestReplay, longestReplay, min(1, length / fullLengthMoving))
        var elapsed = [0.0]
        for i in 1..<count {
            elapsed.append(elapsed[i - 1] + (times[i] - times[i - 1]) * factors[i - 1])
        }
        let scale = duration / elapsed[count - 1]
        elapsed = elapsed.map { $0 * scale }
        elapsed[count - 1] = duration
        return (elapsed, duration)
    }

    private static func cumulativeMiles(points: [MKMapPoint], distancesMi: [Double]) -> [Double] {
        if distancesMi.count == points.count, distancesMi.allSatisfy(\.isFinite) {
            var miles = distancesMi
            for i in 1..<miles.count { miles[i] = max(miles[i], miles[i - 1]) }
            return miles
        }
        var miles = [0.0]
        for i in 1..<points.count {
            miles.append(miles[i - 1] + points[i].distance(to: points[i - 1]) / 1609.344)
        }
        return miles
    }

    private static func usable(_ series: [Double?], count: Int) -> [Double?] {
        (series.count == count && series.contains(where: { $0 != nil })) ? series : []
    }

    static func locate(_ value: Double, in series: [Double]) -> (index: Int, fraction: Double) {
        var low = 0
        var high = series.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if series[middle] <= value { low = middle } else { high = middle }
        }
        let span = series[high] - series[low]
        let fraction = span > 0 ? (value - series[low]) / span : 0
        return (low, min(1, max(0, fraction)))
    }

    private static func reading(_ series: [Double?], _ i: Int, _ f: Double) -> Double? {
        guard !series.isEmpty else { return nil }
        guard let a = series[i] else { return series[i + 1] }
        guard let b = series[i + 1] else { return a }
        return mix(a, b, f)
    }

    static func mix(_ a: Double, _ b: Double, _ f: Double) -> Double {
        a + (b - a) * f
    }
}

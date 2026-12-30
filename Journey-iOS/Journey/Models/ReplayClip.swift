import Foundation
import MapKit

struct ReplayClip {
    struct Cue {
        let photo: JourneyPhoto
        let place: CLLocationCoordinate2D
        let start: TimeInterval
        let duration: TimeInterval
    }

    static let size = CGSize(width: 360, height: 640)
    static let scale: CGFloat = 3
    static let frameRate = 120
    static let outro: TimeInterval = 3
    static let mostPhotos = 24

    private static let shortestCue: TimeInterval = 1.6
    private static let longestCue: TimeInterval = 2.8
    private static let cameraMove: TimeInterval = 2
    // The marker sits below the middle, clear of the photos above it.
    private static let markerDrop = 0.13
    // Closer than the app's replay: clips move faster, and buildings only stand up when near.
    private static let travelSecondsAway: TimeInterval = 5
    // Shares of the camera's distance, so the line looks equally smooth at any zoom.
    private static let routeBlur = 0.015
    private static let statsInterval: TimeInterval = 0.2

    let timeline: ReplayTimeline
    let travel: TimeInterval
    let cues: [Cue]
    private let glide: ReplayGlide
    private let overview: ReplayFlightCamera

    var route: [MKMapPoint] { glide.points }

    var duration: TimeInterval { travel + Self.outro }
    var frameCount: Int { Int((duration * Double(Self.frameRate)).rounded()) }

    static func lengths(for timeline: ReplayTimeline) -> [Int] {
        timeline.duration >= 40 ? [15, 30, Int((timeline.duration + outro).rounded())] : [15, 30]
    }

    // Spread across the journey when there are more than fit.
    static func pickPhotos(_ photos: [JourneyPhoto], on timeline: ReplayTimeline, length: Int) -> [JourneyPhoto] {
        let all = timeline.moments(for: photos).flatMap(\.photos).filter { $0.previewFilename != nil }
        let most = min(mostPhotos, Int((TimeInterval(length) - outro) / shortestCue))
        guard all.count > most else { return all }
        return (0..<most).map { all[$0 * (all.count - 1) / (most - 1)] }
    }

    init(timeline: ReplayTimeline, photos: [JourneyPhoto], length: Int) {
        self.timeline = timeline
        travel = TimeInterval(length) - Self.outro
        glide = ReplayGlide(
            timeline: timeline,
            travel: travel,
            blurMeters: Self.routeBlur * Self.cameraMeters(on: timeline, travel: travel, at: timeline.points[0])
        )
        cues = Self.schedule(timeline.moments(for: photos), on: glide)
        overview = Self.overview(of: glide.points)
    }

    func marker(at time: TimeInterval) -> (point: MKMapPoint, lineFraction: Double) {
        (glide.point(at: time), glide.lineFraction(at: time))
    }

    // Changes a few times a second, so the numbers can be read.
    func stats(at time: TimeInterval) -> ReplaySample {
        let shown = time >= travel ? travel : (time / Self.statsInterval).rounded(.down) * Self.statsInterval
        return timeline.sample(at: glide.elapsed(at: shown))
    }

    func cue(at time: TimeInterval) -> Cue? {
        cues.last { $0.start <= time && time < $0.start + $0.duration }
    }

    func outroShare(at time: TimeInterval) -> Double {
        let share = min(1, max(0, (time - travel) / Self.cameraMove))
        return share * share * (3 - 2 * share)
    }

    func camera(at time: TimeInterval) -> ReplayFlightCamera {
        let place = glide.cameraPoint(at: time)
        let following = ReplayFlightCamera(
            behind: place,
            heading: glide.heading(at: time),
            meters: Self.cameraMeters(on: timeline, travel: travel, at: place),
            drop: Self.markerDrop
        )
        return time > travel ? following.blended(with: overview, share: outroShare(at: time)) : following
    }

    private static func schedule(_ moments: [ReplayMoment], on glide: ReplayGlide) -> [Cue] {
        let stops = moments.flatMap { moment in moment.photos.map { (photo: $0, elapsed: moment.elapsed) } }
        var starts: [TimeInterval] = []
        for stop in stops {
            let arrival = glide.time(ofElapsed: stop.elapsed)
            starts.append(max(arrival, (starts.last ?? -shortestCue) + shortestCue))
        }
        // Photos near the end move up so each still gets its time before the outro.
        for i in starts.indices {
            starts[i] = max(0, min(starts[i], glide.travel - shortestCue * Double(starts.count - i)))
        }
        return stops.indices.map { i in
            let next = i + 1 < starts.count ? starts[i + 1] : glide.travel
            return Cue(
                photo: stops[i].photo,
                place: glide.point(at: glide.time(ofElapsed: stops[i].elapsed)).coordinate,
                start: starts[i],
                duration: min(longestCue, next - starts[i])
            )
        }
    }

    private static func cameraMeters(on timeline: ReplayTimeline, travel: TimeInterval, at point: MKMapPoint) -> Double {
        let rate = timeline.duration / travel
        return ReplayFlightCamera.followMeters(in: timeline, at: point, secondsAway: rate * travelSecondsAway)
    }

    private static func overview(of points: [MKMapPoint]) -> ReplayFlightCamera {
        let xs = points.map(\.x), ys = points.map(\.y)
        let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
        let minY = ys.min() ?? 0, maxY = ys.max() ?? 0
        let center = MKMapPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2)
        let perMeter = MKMapPointsPerMeterAtLatitude(center.coordinate.latitude)
        return ReplayFlightCamera(
            fitting: CGSize(width: (maxX - minX) / perMeter, height: (maxY - minY) / perMeter),
            around: center,
            into: CGSize(width: 0.72, height: 0.52),
            aspect: Double(size.width / size.height)
        )
    }
}

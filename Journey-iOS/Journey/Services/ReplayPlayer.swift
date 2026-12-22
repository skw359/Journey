// Plays a journey's replay, frame by frame.

import QuartzCore
import Observation

enum ReplayMetric {
    case elevation, speed
}

@Observable
final class ReplayPlayer {
    private static let photoTime: TimeInterval = 2.5
    // After a pause in drawing, carry on from the same place instead of jumping ahead.
    private static let longestFrame: TimeInterval = 0.5
    private static let chartSteps = 160
    private static let flatElevationMeters = 8.0

    private(set) var timeline: ReplayTimeline
    private(set) var moments: [ReplayMoment] = []
    private(set) var charts: [ReplayMetric: [Double]] = [:]
    private(set) var defaultMetric: ReplayMetric?
    private(set) var elapsed: TimeInterval = 0
    private(set) var moment: ReplayMoment?
    private(set) var isPlaying = false
    private(set) var hasEnded = false
    var rate = 1.0
    @ObservationIgnored var isScrubbing = false
    @ObservationIgnored private var photos: [JourneyPhoto]
    @ObservationIgnored private var ticker: FrameTicker?
    @ObservationIgnored private var lastFrame: TimeInterval?

    init(timeline: ReplayTimeline, photos: [JourneyPhoto]) {
        self.timeline = timeline
        self.photos = photos
        moments = timeline.moments(for: photos)
        buildCharts()
        seek(to: 0)
    }

    var sample: ReplaySample { timeline.sample(at: elapsed) }
    var progress: Double { elapsed / timeline.duration }

    // The detailed track replaces the preview mid-replay, so the place is kept by time.
    func replaceTimeline(_ next: ReplayTimeline) {
        let place: TimeInterval
        if hasEnded {
            place = next.duration
        } else if elapsed == 0 {
            place = 0
        } else {
            place = next.elapsed(atTime: sample.time)
        }
        timeline = next
        moments = next.moments(for: photos)
        buildCharts()
        seek(to: place)
    }

    func setPhotos(_ next: [JourneyPhoto]) {
        guard next != photos else { return }
        photos = next
        moments = timeline.moments(for: next)
        seek(to: elapsed)
    }

    func seek(to target: TimeInterval) {
        let place = min(max(target, 0), timeline.duration)
        elapsed = place
        let ended = place >= timeline.duration
        if hasEnded != ended { hasEnded = ended }
        let current = moments.last { $0.elapsed <= place }
        let shown = current.flatMap { place - $0.elapsed < Self.photoTime * rate ? $0 : nil }
        if moment != shown { moment = shown }
    }

    func togglePlaying() {
        if isPlaying { pause() } else { play() }
    }

    func play() {
        guard !isPlaying else { return }
        if hasEnded { seek(to: 0) }
        isPlaying = true
        lastFrame = nil
        let ticker = FrameTicker { [weak self] timestamp in self?.advance(to: timestamp) }
        ticker.start()
        self.ticker = ticker
    }

    func pause() {
        ticker?.stop()
        ticker = nil
        if isPlaying { isPlaying = false }
    }

    private func advance(to timestamp: TimeInterval) {
        let frame = min(Self.longestFrame, max(0, timestamp - (lastFrame ?? timestamp)))
        lastFrame = timestamp
        guard !isScrubbing else { return }
        seek(to: elapsed + frame * rate)
        if hasEnded { pause() }
    }

    private func buildCharts() {
        let samples = (0...Self.chartSteps).map {
            timeline.sample(at: timeline.duration * Double($0) / Double(Self.chartSteps))
        }
        var charts: [ReplayMetric: [Double]] = [:]
        var isFlat = true
        if timeline.hasElevation {
            let values = samples.map { $0.elevationMeters ?? 0 }
            let low = values.min() ?? 0
            let range = (values.max() ?? 0) - low
            isFlat = range < Self.flatElevationMeters
            charts[.elevation] = values.map { range > 0 ? ($0 - low) / range : 0 }
        }
        if timeline.hasSpeed {
            let values = samples.map { $0.speedMph ?? 0 }
            let top = values.max() ?? 0
            charts[.speed] = values.map { top > 0 ? $0 / top : 0 }
        }
        self.charts = charts
        if charts[.elevation] != nil, !isFlat || charts[.speed] == nil {
            defaultMetric = .elevation
        } else {
            defaultMetric = charts[.speed] != nil ? .speed : nil
        }
    }
}

private final class FrameTicker: NSObject {
    private let onFrame: (TimeInterval) -> Void
    private var link: CADisplayLink?

    init(onFrame: @escaping (TimeInterval) -> Void) {
        self.onFrame = onFrame
        super.init()
    }

    func start() {
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        onFrame(link.timestamp)
    }
}

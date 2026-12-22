import XCTest
import CoreLocation
@testable import Journey

@MainActor
final class ReplayTests: XCTestCase {
    private let start: TimeInterval = 1_780_000_000

    private func line(_ count: Int) -> [CLLocationCoordinate2D] {
        (0..<count).map { CLLocationCoordinate2D(latitude: 40 + Double($0) * 0.001, longitude: -74) }
    }

    private func drive(_ count: Int, every step: TimeInterval = 10) throws -> ReplayTimeline {
        try XCTUnwrap(ReplayTimeline(
            coordinates: line(count),
            timesMs: (0..<count).map { (start + Double($0) * step) * 1000 },
            distancesMi: (0..<count).map { Double($0) * 0.069 },
            elevationsM: (0..<count).map { 100 + Double($0) },
            speedsMph: Array(repeating: 25, count: count)
        ))
    }

    private func photo(_ id: String, takenAfter seconds: TimeInterval? = nil, location: String? = nil, status: String = "ready") throws -> JourneyPhoto {
        var fields = ["\"id\":\"\(id)\"", "\"filename\":\"\(id).jpg\"", "\"kind\":\"photo\"", "\"status\":\"\(status)\""]
        if let seconds {
            let date = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: start + seconds))
            fields.append("\"takenAt\":\"\(date)\"")
        }
        fields.append("\"location\":\(location ?? "null")")
        return try JSONDecoder().decode(JourneyPhoto.self, from: Data("{\(fields.joined(separator: ","))}".utf8))
    }

    func testReplaysLastThirtyToSixtySeconds() throws {
        XCTAssertEqual(try drive(7).duration, 30, accuracy: 0.5)
        XCTAssertEqual(try drive(361).duration, 45, accuracy: 0.001)
        XCTAssertEqual(try drive(5000).duration, 60)
    }

    // Expected values come from buildTimeline in client/src/utils/replay.js.
    func testMatchesTheWebReplay() throws {
        var times: [Double] = []
        var time = start
        for i in 0..<240 {
            if i > 0 { time += i == 80 ? 3600 : i == 160 ? 2400 : 10 }
            times.append(time * 1000)
        }
        let timeline = try XCTUnwrap(ReplayTimeline(
            coordinates: (0..<240).map { CLLocationCoordinate2D(latitude: 40 + Double($0 < 80 ? $0 : $0 - 1) * 0.001, longitude: -74) },
            timesMs: times,
            distancesMi: (0..<240).map { Double($0) * 0.07 },
            elevationsM: (0..<240).map { 100 + Double($0) }
        ))

        XCTAssertEqual(timeline.duration, 39.875, accuracy: 0.001)
        for (share, seconds, miles, elevation) in [(0.25, 616.2, 4.3134, 161.62), (0.5, 4785.0, 8.365, 219.5), (0.75, 7753.8, 12.4166, 277.38)] {
            let sample = timeline.sample(at: timeline.duration * share)
            XCTAssertEqual(sample.time - start, seconds, accuracy: 0.1)
            XCTAssertEqual(sample.miles, miles, accuracy: 0.001)
            XCTAssertEqual(try XCTUnwrap(sample.elevationMeters), elevation, accuracy: 0.01)
        }
        let stop = timeline.elapsed(atTime: times[80] / 1000) - timeline.elapsed(atTime: times[79] / 1000)
        XCTAssertEqual(stop, 0.7668, accuracy: 0.001)
        let moments = timeline.moments(for: [try photo("a", takenAfter: 500)])
        XCTAssertEqual(try XCTUnwrap(moments.first).elapsed, 8.0889, accuracy: 0.001)
    }

    func testTheLineIsDrawnAsFarAsTheMarker() throws {
        let timeline = try drive(361)
        XCTAssertEqual(timeline.sample(at: 0).lineFraction, 0)
        XCTAssertEqual(timeline.sample(at: timeline.duration / 2).lineFraction, 0.5, accuracy: 0.01)
        XCTAssertEqual(timeline.sample(at: timeline.duration).lineFraction, 1, accuracy: 1e-9)
    }

    // A track through (east, north) meters near the equator, a point every 10 seconds.
    private func path(_ places: [(Double, Double)]) throws -> ReplayTimeline {
        try XCTUnwrap(ReplayTimeline(
            coordinates: places.map { CLLocationCoordinate2D(latitude: $0.1 / 111_320, longitude: $0.0 / 111_320) },
            timesMs: places.indices.map { (start + Double($0) * 10) * 1000 }
        ))
    }

    private func leg(_ from: (Double, Double), _ to: (Double, Double), _ count: Int) -> [(Double, Double)] {
        (0..<count).map { i in
            let share = Double(i) / Double(count)
            return (from.0 + (to.0 - from.0) * share, from.1 + (to.1 - from.1) * share)
        }
    }

    // Expected values come from buildHeadings in client/src/utils/replay.js.
    func testTheCameraHeadingMatchesTheWebReplay() throws {
        let corner = try path(leg((0, 0), (0, 20_000), 100) + leg((0, 20_000), (20_000, 20_000), 101))
        for (share, heading) in [(0, 0), (0.25, 0), (0.45, 5.081), (0.5, 44.869), (0.55, 84.849), (1, 90)] {
            XCTAssertEqual(corner.headings.heading(at: corner.duration * share), heading, accuracy: 0.05)
        }
        let south = try path(leg((0, 0), (4000, -20_000), 100) + leg((4000, -20_000), (0, -40_000), 101))
        for (share, heading) in [(0, 168.69), (0.45, 170.1), (0.5, 179.97), (0.55, 189.883), (1, 191.31)] {
            XCTAssertEqual(south.headings.heading(at: south.duration * share), heading, accuracy: 0.05)
        }
    }

    func testTheCameraStaysSteadyThroughStopsAndLaps() throws {
        let wandering = (0..<120).map { (step: Int) -> (Double, Double) in
            (10_000 + Double(step % 3) * 8, Double(step % 5) * 6)
        }
        let stop = try path(leg((0, 0), (10_000, 0), 100) + wandering + leg((10_000, 0), (20_000, 0), 100))
        let laps = try path((0..<1500).map { (sin(Double($0) / 8) * 64, cos(Double($0) / 8) * 64) })
        for step in 1...300 {
            XCTAssertEqual(stop.headings.heading(at: Double(step) * 0.1), 90, accuracy: 5)
            let turn = laps.headings.heading(at: Double(step) * 0.2) - laps.headings.heading(at: Double(step) * 0.2 - 0.1)
            XCTAssertLessThanOrEqual(abs(turn), 9)
        }
        let still = try path([(0, 0), (0, 0), (0, 0)])
        XCTAssertEqual(still.headings.heading(at: still.duration), 0)
    }

    func testTheCameraFliesBehindTheMarker() throws {
        let timeline = try drive(361)
        let sample = timeline.sample(at: timeline.duration / 2)
        let centered = ReplayFlightCamera(following: sample, in: timeline, drop: 0)
        XCTAssertEqual(centered.center.x, sample.point.x, accuracy: 1)
        XCTAssertEqual(centered.center.y, sample.point.y, accuracy: 1)
        XCTAssertEqual(centered.heading, 0, accuracy: 0.01)
        // 40 km in 45 seconds, nine seconds away.
        XCTAssertEqual(centered.meters, 8000, accuracy: 100)

        // Map points run south, so looking ahead of a marker heading north lowers y.
        XCTAssertLessThan(ReplayFlightCamera(following: sample, in: timeline, drop: 0.1).center.y, sample.point.y)
        XCTAssertGreaterThan(ReplayFlightCamera(following: sample, in: timeline, drop: -0.1).center.y, sample.point.y)

        let walk = try path(leg((0, 0), (0, 300), 30))
        XCTAssertEqual(ReplayFlightCamera(following: walk.sample(at: 0), in: walk, drop: 0).meters, 900)
    }

    func testTheCameraTurnsTheShortWayAndSettles() throws {
        let point = try drive(2).points[0]
        let target = ReplayFlightCamera(center: point, meters: 1000, pitch: 60, heading: 10)
        var camera = ReplayFlightCamera(center: point, meters: 100_000, pitch: 0, heading: 350)
        let first = camera.eased(toward: target, over: 0.1)
        XCTAssertGreaterThan(first.heading, 350)
        XCTAssertLessThan(first.meters, 100_000)
        for _ in 0..<600 { camera = camera.eased(toward: target, over: 1.0 / 60) }
        XCTAssertEqual(camera.mapCamera.heading, 10, accuracy: 0.01)
        XCTAssertEqual(camera.meters, 1000, accuracy: 0.1)
        XCTAssertEqual(camera.pitch, 60, accuracy: 0.01)
    }

    func testMissingTimesAreSpreadFromStartToEnd() throws {
        let from = Date(timeIntervalSince1970: start)
        for times in [[], [1, 2], Array(repeating: start * 1000, count: 11)] as [[Double]] {
            let timeline = try XCTUnwrap(ReplayTimeline(
                coordinates: line(11), timesMs: times, start: from, end: from.addingTimeInterval(600)
            ))
            XCTAssertTrue(timeline.hasClock)
            XCTAssertEqual(timeline.sample(at: timeline.duration / 2).time, start + 300, accuracy: 0.01)
        }

        let undated = try XCTUnwrap(ReplayTimeline(coordinates: line(11)))
        XCTAssertFalse(undated.hasClock)
        XCTAssertFalse(undated.hasSpeed)
        XCTAssertGreaterThan(undated.sample(at: undated.duration).miles, 0)
        XCTAssertNil(ReplayTimeline(coordinates: line(1)))
    }

    func testAJourneyThatNeverMovedStillPlays() throws {
        let timeline = try XCTUnwrap(ReplayTimeline(
            coordinates: Array(repeating: line(1)[0], count: 10),
            timesMs: (0..<10).map { (start + Double($0) * 60) * 1000 }
        ))
        let sample = timeline.sample(at: timeline.duration / 2)
        XCTAssertEqual(sample.time, start + 270, accuracy: 0.01)
        XCTAssertEqual(sample.lineFraction, 0)
    }

    func testPhotosArePlacedByTimeThenLocation() throws {
        let timeline = try drive(361)
        let moments = timeline.moments(for: [
            try photo("middle", takenAfter: 1800),
            try photo("together", takenAfter: 1805),
            try photo("just-before", takenAfter: -300),
            try photo("wrong-clock", takenAfter: -36_000, location: #"{"lat":40.09,"lon":-74.001,"source":"exif"}"#),
            try photo("far-away", location: #"{"lat":41,"lon":-75}"#),
            try photo("unplaced"),
            try photo("converting", takenAfter: 1200, status: "processing")
        ])
        XCTAssertEqual(moments.map { $0.photos.map(\.id) }, [["just-before"], ["wrong-clock"], ["middle", "together"]])
        XCTAssertEqual(moments[0].elapsed, 0)
        XCTAssertEqual(moments[1].elapsed, timeline.duration / 4, accuracy: 0.01)
    }

    func testThePlayerKeepsItsPlaceWhenTheFinerTrackArrives() throws {
        let player = ReplayPlayer(timeline: try drive(37, every: 100), photos: [])
        player.seek(to: player.timeline.duration * 0.3)
        let before = player.sample.time
        player.replaceTimeline(try drive(361))
        XCTAssertEqual(player.sample.time, before, accuracy: 0.01)

        player.seek(to: 1000)
        XCTAssertTrue(player.hasEnded)
        player.replaceTimeline(try drive(721))
        XCTAssertTrue(player.hasEnded)
        XCTAssertEqual(player.progress, 1)
    }

    func testPhotosShowForAWhileAndLongerAtSpeed() throws {
        let player = ReplayPlayer(timeline: try drive(361), photos: [try photo("a", takenAfter: 1800)])
        let at = try XCTUnwrap(player.moments.first).elapsed
        player.seek(to: at - 0.01)
        XCTAssertNil(player.moment)
        player.seek(to: at + 2.4)
        XCTAssertEqual(player.moment?.id, "a")
        player.seek(to: at + 2.6)
        XCTAssertNil(player.moment)
        player.rate = 4
        player.seek(to: at + 9.9)
        XCTAssertEqual(player.moment?.id, "a")
    }

    func testFlatJourneysOpenOnTheSpeedChart() throws {
        let hilly = ReplayPlayer(timeline: try drive(361), photos: [])
        XCTAssertEqual(hilly.defaultMetric, .elevation)
        let flat = ReplayPlayer(timeline: try XCTUnwrap(ReplayTimeline(
            coordinates: line(20),
            elevationsM: Array(repeating: 12, count: 20),
            speedsMph: Array(repeating: 30, count: 20)
        )), photos: [])
        XCTAssertEqual(flat.defaultMetric, .speed)
    }
}

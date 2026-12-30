import AVFoundation
import MapKit
import XCTest
@testable import Journey

@MainActor
final class ReplayClipTests: XCTestCase {
    private let start: TimeInterval = 1_780_000_000

    // 361 points heading north, 111 m and 10 seconds apart.
    private func detail(points: Int = 361, photos: String = "") throws -> JourneyDetail {
        let coordinates = (0..<points).map { "[\(40 + Double($0) * 0.001),-74]" }.joined(separator: ",")
        let times = (0..<points).map { "\((start + Double($0) * 10) * 1000)" }.joined(separator: ",")
        let miles = (0..<points).map { "\(Double($0) * 0.069)" }.joined(separator: ",")
        let json = """
        {"id":"j","name":"Drive","coordinates":[\(coordinates)],"profileTimeMs":[\(times)],"profileDistMi":[\(miles)],"photos":[\(photos)]}
        """
        return try JSONDecoder().decode(JourneyDetail.self, from: Data(json.utf8))
    }

    private func photo(_ id: String, takenAfter seconds: TimeInterval? = nil, lat: Double? = nil) throws -> JourneyPhoto {
        let taken = seconds.map { "\"\(ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: start + $0)))\"" } ?? "null"
        let location = lat.map { "{\"lat\":\($0),\"lon\":-74}" } ?? "null"
        let json = """
        {"id":"\(id)","filename":"\(id).jpg","kind":"photo","status":"ready","takenAt":\(taken),"location":\(location)}
        """
        return try JSONDecoder().decode(JourneyPhoto.self, from: Data(json.utf8))
    }

    private func timeline(hiding meters: Double = 0) throws -> ReplayTimeline {
        let detail = try detail()
        return try XCTUnwrap(ReplayTimeline(detail: detail, hiding: HiddenEnds(route: detail.routeCoordinates, meters: meters)))
    }

    func testHidingTheEndsRemovesEverythingNearThem() throws {
        let detail = try detail()
        let route = detail.routeCoordinates
        let first = MKMapPoint(route[0]), last = MKMapPoint(route[route.count - 1])
        for meters in [400.0, 800, 1600] {
            let hidden = try timeline(hiding: meters)
            for point in hidden.points {
                XCTAssertGreaterThan(point.distance(to: first), meters)
                XCTAssertGreaterThan(point.distance(to: last), meters)
            }
            // A zone reaches at most its radius plus half a cell's diagonal.
            XCTAssertLessThan(hidden.points[0].distance(to: first), meters * 2.5 + 112)
            XCTAssertEqual(hidden.sample(at: 0).miles, 0)
            XCTAssertGreaterThan(hidden.sample(at: 0).time, start)
        }
        XCTAssertEqual(try timeline().points.count, route.count)
    }

    func testAShortJourneyCannotHideItsEnds() throws {
        let short = try detail(points: 4)
        XCTAssertNil(ReplayTimeline(detail: short, hiding: HiddenEnds(route: short.routeCoordinates, meters: 400)))
    }

    func testPhotosNearHiddenEndsAreLeftOut() throws {
        let ends = HiddenEnds(route: try detail().routeCoordinates, meters: 400)
        XCTAssertFalse(ends.allows(try photo("home", takenAfter: 0, lat: 40)))
        XCTAssertFalse(ends.allows(try photo("unplaced", takenAfter: -200)))
        XCTAssertTrue(ends.allows(try photo("road", takenAfter: 1800, lat: 40.18)))
        let open = HiddenEnds(route: try detail().routeCoordinates, meters: 0)
        XCTAssertTrue(open.allows(try photo("unplaced", takenAfter: -200)))
    }

    func testEveryPhotoGetsItsTimeBeforeTheOutro() throws {
        let timeline = try timeline()
        let photos = try [3590, 3592, 3594, 3596, 3600].map { try photo("p\(Int($0))", takenAfter: $0) }
            + [photo("early", takenAfter: 600)]
        let clip = ReplayClip(timeline: timeline, photos: photos, length: 15)
        XCTAssertEqual(clip.cues.map(\.photo.id), ["early", "p3590", "p3592", "p3594", "p3596", "p3600"])
        XCTAssertEqual(clip.cues[0].start, 2, accuracy: 0.6)
        for (cue, next) in zip(clip.cues, clip.cues.dropFirst()) {
            XCTAssertLessThanOrEqual(cue.start + cue.duration, next.start + 1e-9)
        }
        for cue in clip.cues { XCTAssertGreaterThanOrEqual(cue.duration, 1.6 - 1e-9) }
        let last = try XCTUnwrap(clip.cues.last)
        XCTAssertLessThanOrEqual(last.start + last.duration, clip.travel + 1e-9)
        XCTAssertNil(clip.cue(at: clip.cues[0].start - 0.05))
        XCTAssertEqual(clip.cue(at: clip.cues[0].start + 0.05)?.photo.id, "early")
    }

    func testTooManyPhotosAreThinnedOutEvenly() throws {
        let timeline = try timeline()
        let photos = try (0..<100).map { try photo("p\($0)", takenAfter: Double($0) * 36) }
        let picked = ReplayClip.pickPhotos(photos, on: timeline, length: 15)
        XCTAssertEqual(picked.count, 7)
        XCTAssertEqual(picked.first?.id, "p0")
        XCTAssertEqual(picked.last?.id, "p99")
        XCTAssertEqual(ReplayClip(timeline: timeline, photos: picked, length: 15).cues.count, 7)
        XCTAssertEqual(ReplayClip.pickPhotos(photos, on: timeline, length: 48).count, ReplayClip.mostPhotos)
        XCTAssertEqual(ReplayClip.pickPhotos(Array(photos.prefix(3)), on: timeline, length: 15).count, 3)
    }

    func testTheClipLastsAsLongAsChosen() throws {
        let timeline = try timeline()
        XCTAssertEqual(ReplayClip.lengths(for: timeline), [15, 30, 48])
        for length in [15, 30, 48] {
            let clip = ReplayClip(timeline: timeline, photos: [], length: length)
            XCTAssertEqual(clip.frameCount, length * ReplayClip.frameRate)
            XCTAssertEqual(clip.marker(at: 0).lineFraction, 0, accuracy: 1e-9)
            XCTAssertEqual(clip.marker(at: clip.travel).lineFraction, 1, accuracy: 1e-9)
            XCTAssertEqual(clip.marker(at: clip.duration).lineFraction, 1, accuracy: 1e-9)
        }
    }

    func testTheCameraMovesSmoothlyAndEndsOverTheWholeRoute() throws {
        let clip = ReplayClip(timeline: try timeline(), photos: [], length: 15)
        var last = clip.camera(at: 0)
        for frame in 1..<clip.frameCount {
            let camera = clip.camera(at: Double(frame) / Double(ReplayClip.frameRate))
            let moved = last.center.distance(to: camera.center)
            XCTAssertLessThan(moved, last.meters * 0.1, "frame \(frame)")
            XCTAssertLessThan(abs(log(camera.meters / last.meters)), 0.15, "frame \(frame)")
            last = camera
        }
        XCTAssertEqual(last.center.coordinate.latitude, 40.18, accuracy: 0.001)
        XCTAssertEqual(last.pitch, ReplayFlightCamera.overviewPitch, accuracy: 0.001)
        // The route is 40 km tall and the view is 30 degrees high.
        XCTAssertGreaterThan(last.meters * 2 * tan(15 * Double.pi / 180), 40_000)
    }

    // A drive with GPS drift, points that jump away and back, a stop with wandering and a lost signal.
    private func roughDrive() throws -> ReplayTimeline {
        var random = SeededRandom(7)
        var places: [CLLocationCoordinate2D] = []
        var times: [Double] = []
        var time = start
        var drift = (0.0, 0.0)
        for i in 0..<900 {
            if (400..<430).contains(i) { time += 1; continue }
            drift.0 = drift.0 * 0.8 + random.unit() * 4
            drift.1 = drift.1 * 0.8 + random.unit() * 4
            var north = Double(min(i, 450)) * 12 + drift.0
            let east = Double(max(0, i - 450)) * 12 + drift.1
            if i % 97 == 50 { north += 300 }
            for _ in 0..<(i == 200 ? 120 : 1) {
                let wander = i == 200 ? (random.unit() * 15, random.unit() * 15) : (0, 0)
                places.append(CLLocationCoordinate2D(latitude: (north + wander.0) / 111_320, longitude: (east + wander.1) / 111_320))
                times.append(time * 1000)
                time += 1
            }
        }
        return try XCTUnwrap(ReplayTimeline(coordinates: places, timesMs: times))
    }

    func testGPSHiccupsDoNotShowInTheMotion() throws {
        let timeline = try roughDrive()
        for length in [15, 30] {
            let clip = ReplayClip(timeline: timeline, photos: [], length: length)
            let frames = Int(clip.travel * 120)
            let markers = (0...frames).map { clip.marker(at: Double($0) / 120).point }
            let cameras = (0...frames).map { clip.camera(at: Double($0) / 120) }
            let steps = zip(markers.dropFirst(), markers).map { $0.distance(to: $1) }
            let average = steps.reduce(0, +) / Double(steps.count)
            // The first and last second speed up and slow down.
            for i in 120..<(steps.count - 120) {
                XCTAssertGreaterThan(steps[i], average * 0.4, "stalls at frame \(i)")
                XCTAssertLessThan(steps[i], average * 2, "leaps at frame \(i)")
                XCTAssertEqual(steps[i], steps[i - 1], accuracy: average * 0.1, "jerks at frame \(i)")
            }
            for i in 1...frames {
                let turn = abs(cameras[i].heading - cameras[i - 1].heading)
                XCTAssertLessThan(turn, 0.5, "swings at frame \(i)")
                XCTAssertLessThan(cameras[i].center.distance(to: cameras[i - 1].center), cameras[i].meters * 0.01, "frame \(i)")
            }
        }
    }

    func testTheSmoothedRouteStaysCloseToTheRealOne() throws {
        let clip = ReplayClip(timeline: try roughDrive(), photos: [], length: 30)
        func meters(_ point: MKMapPoint) -> (north: Double, east: Double) {
            (point.coordinate.latitude * 111_320, point.coordinate.longitude * 111_320)
        }
        for point in clip.route {
            let place = meters(point)
            let offRoad = min(abs(place.east), abs(place.north - 5400))
            XCTAssertLessThan(offRoad, 45)
        }
        XCTAssertEqual(clip.stats(at: 0).miles, 0)
        XCTAssertEqual(clip.stats(at: clip.duration).time, clip.timeline.sample(at: clip.timeline.duration).time, accuracy: 0.01)
    }

    func testTheWriterMakesAVerticalVideo() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let view = UIView(frame: CGRect(origin: .zero, size: ReplayClip.size))
        view.backgroundColor = .red
        let corner = UIView(frame: CGRect(x: 0, y: 0, width: 180, height: 320))
        corner.backgroundColor = .blue
        view.addSubview(corner)
        window.addSubview(view)
        window.isHidden = false
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(200))

        let writer = try ReplayClipWriter(url: url)
        for _ in 0..<15 { try await writer.append(view) }
        try await writer.finish()

        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, 15 / Double(ReplayClip.frameRate), accuracy: 0.01)
        let track = try await asset.loadTracks(withMediaType: .video)[0]
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
        let metadata = try await asset.load(.metadata)
        let intent = try XCTUnwrap(metadata.first { $0.identifier == .quickTimeMetadataFullFrameRatePlaybackIntent })
        let plays = try await intent.load(.numberValue)
        XCTAssertEqual(plays, 1)
        let picture = try await AVAssetImageGenerator(asset: asset).image(at: .zero).image
        XCTAssertGreaterThan(try color(of: picture, x: 100, y: 100).blue, 200)
        XCTAssertGreaterThan(try color(of: picture, x: 980, y: 100).red, 200)
        XCTAssertGreaterThan(try color(of: picture, x: 100, y: 1800).red, 200)
    }

    private func color(of image: CGImage, x: Int, y: Int) throws -> (red: UInt8, blue: UInt8) {
        let pixel = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (bytes[0], bytes[2])
    }
}

private struct SeededRandom {
    private var state: UInt64

    init(_ seed: UInt64) { state = seed }

    // Between -1 and 1.
    mutating func unit() -> Double {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Double(state >> 33) / Double(1 << 30) - 1
    }
}

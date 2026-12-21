// The Year in Review Earth and Moon, as drawn by the web's EarthMoon.jsx.

import SwiftUI
import simd

// YearReviewLand.json lists the Fibonacci lattice points on land (Natural Earth via world-atlas).
nonisolated enum GlobeLand {
    static func load() async -> [SIMD3<Double>] {
        await Task.detached(priority: .userInitiated) { GlobeLand.points() }.value
    }

    private static func points() -> [SIMD3<Double>] {
        guard let url = Bundle.main.url(forResource: "YearReviewLand", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let count = json["count"] as? Int,
              let land = json["land"] as? [Int] else { return [] }
        let golden = Double.pi * (3 - sqrt(5))
        return land.map { i in
            let y = 1 - (2 * (Double(i) + 0.5)) / Double(count)
            let r = sqrt(1 - y * y)
            let theta = golden * Double(i)
            return SIMD3(cos(theta) * r, y, sin(theta) * r)
        }
    }

    // Returns screen [x, y up, depth]; depth > 0 faces the viewer.
    static func orient(_ p: SIMD3<Double>, spin: Double, tilt: Double, pitch: Double) -> SIMD3<Double> {
        let x1 = p.x * cos(spin) + p.z * sin(spin)
        let z1 = -p.x * sin(spin) + p.z * cos(spin)
        let y2 = p.y * cos(pitch) - z1 * sin(pitch)
        let z2 = p.y * sin(pitch) + z1 * cos(pitch)
        return SIMD3(x1 * cos(tilt) - y2 * sin(tilt), x1 * sin(tilt) + y2 * cos(tilt), z2)
    }
}

struct YearReviewGlobe: View {
    let laps: Double
    let active: Bool
    var accent: Color = AppConstants.journeyGreen

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dots: [SIMD3<Double>] = []
    @State private var origin = Date()
    @State private var bandStart: Date?

    private static let tilt = 23.4 * Double.pi / 180
    private static let pitch = 16 * Double.pi / 180
    private static let bandSeconds = 2.8

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !active || reduceMotion)) { timeline in
            Canvas { context, size in
                let elapsed = reduceMotion ? 0 : timeline.date.timeIntervalSince(origin)
                draw(in: &context, size: size, elapsed: elapsed, progress: bandProgress(at: timeline.date))
            }
        }
        .aspectRatio(1.5, contentMode: .fit)
        .task {
            if dots.isEmpty { dots = await GlobeLand.load() }
        }
        .onChange(of: active, initial: true) { _, isActive in
            if isActive && bandStart == nil { bandStart = Date() }
        }
        .accessibilityHidden(true)
    }

    private func bandProgress(at date: Date) -> Double {
        if reduceMotion { return 1 }
        guard let bandStart else { return 0 }
        let t = min(1, max(0, date.timeIntervalSince(bandStart) / Self.bandSeconds))
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, elapsed: Double, progress: Double) {
        let w = size.width
        let h = size.height
        let r = min(w * 0.24, h * 0.36)
        let c = CGPoint(x: w / 2, y: h / 2)
        let spin = 2.2 + elapsed * 0.16
        let moonAngle = 0.6 + elapsed * 0.32

        drawStars(in: &context, size: size, elapsed: elapsed)

        let orbitRadius = r * 1.85
        let flat = 0.24
        let moonDepth = sin(moonAngle)
        let moon = CGPoint(x: c.x + orbitRadius * cos(moonAngle), y: c.y + orbitRadius * flat * moonDepth)
        let moonRadius = r * 0.2 * (1 + 0.12 * moonDepth)
        drawOrbit(in: &context, center: c, radius: orbitRadius, flat: flat, front: false)
        if moonDepth < 0 { drawMoon(in: &context, at: moon, radius: moonRadius) }

        let rings = (0..<min(4, Int(ceil(laps * progress)))).map { k in (k, min(1, laps * progress - Double(k))) }
        drawTrack(in: &context, center: c, radius: r, front: false)
        for ring in rings { drawRing(in: &context, k: ring.0, fraction: ring.1, center: c, radius: r, spin: spin, front: false) }

        let glowRect = CGRect(x: c.x - r * 1.45, y: c.y - r * 1.45, width: r * 2.9, height: r * 2.9)
        context.fill(Path(ellipseIn: glowRect), with: .radialGradient(
            Gradient(colors: [Color(red: 0.27, green: 0.63, blue: 1).opacity(0.35), .clear]),
            center: c, startRadius: r * 0.9, endRadius: r * 1.45))

        let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        context.fill(disc, with: .radialGradient(
            Gradient(colors: [Color(red: 0.11, green: 0.31, blue: 0.53), Color(red: 0.04, green: 0.15, blue: 0.28), Color(red: 0.01, green: 0.04, blue: 0.09)]),
            center: CGPoint(x: c.x - r * 0.45, y: c.y - r * 0.4), startRadius: r * 0.1, endRadius: r * 1.1))

        drawLand(in: &context, center: c, radius: r, spin: spin)

        context.fill(disc, with: .linearGradient(
            Gradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.05), location: 0.55), .init(color: .black.opacity(0.55), location: 1)]),
            startPoint: CGPoint(x: c.x - r * 0.66, y: c.y - r * 0.54), endPoint: CGPoint(x: c.x + r, y: c.y + r * 0.6)))

        drawTrack(in: &context, center: c, radius: r, front: true)
        for ring in rings { drawRing(in: &context, k: ring.0, fraction: ring.1, center: c, radius: r, spin: spin, front: true) }
        drawOrbit(in: &context, center: c, radius: orbitRadius, flat: flat, front: true)
        if moonDepth >= 0 { drawMoon(in: &context, at: moon, radius: moonRadius) }
    }

    private func drawStars(in context: inout GraphicsContext, size: CGSize, elapsed: Double) {
        var path = Path()
        for i in 0..<80 {
            let fx = fract(sin(Double(i) * 127.1 + 311.7) * 43758.5453)
            let fy = fract(sin(Double(i) * 127.1 + 623.4) * 43758.5453)
            let s = 0.5 + fract(sin(Double(i) * 127.1 + 935.1) * 43758.5453) * 1.2
            path.addRect(CGRect(x: fx * size.width, y: fy * size.height, width: s, height: s))
        }
        let twinkle = reduceMotion ? 0.5 : 0.4 + 0.15 * sin(elapsed * 1.3)
        context.fill(path, with: .color(.white.opacity(twinkle)))
    }

    private func drawLand(in context: inout GraphicsContext, center c: CGPoint, radius r: Double, spin: Double) {
        guard !dots.isEmpty else { return }
        let shades = 8
        var buckets = Array(repeating: Path(), count: shades)
        let light = simd_normalize(SIMD3<Double>(-0.55, 0.45, 0.7))
        let dot = max(1.2, r * 0.016)
        for p in dots {
            let s = GlobeLand.orient(p, spin: spin, tilt: Self.tilt, pitch: Self.pitch)
            guard s.z > 0.02 else { continue }
            let lit = max(0, simd_dot(s, light))
            let bucket = min(shades - 1, Int(lit * Double(shades)))
            buckets[bucket].addRect(CGRect(x: c.x + s.x * r - dot / 2, y: c.y - s.y * r - dot / 2, width: dot, height: dot))
        }
        for (index, path) in buckets.enumerated() {
            context.fill(path, with: .color(accent.opacity(0.18 + 0.82 * Double(index) / Double(shades - 1))))
        }
    }

    private func drawTrack(in context: inout GraphicsContext, center c: CGPoint, radius r: Double, front: Bool) {
        var path = Path()
        var drawing = false
        for i in 0...180 {
            let a = Double(i) / 180 * 2 * Double.pi
            let s = GlobeLand.orient(SIMD3(sin(a) * 1.04, 0, cos(a) * 1.04), spin: 0, tilt: Self.tilt, pitch: Self.pitch)
            let point = CGPoint(x: c.x + s.x * r, y: c.y - s.y * r)
            if (s.z > 0) == front {
                if drawing { path.addLine(to: point) } else { path.move(to: point) }
                drawing = true
            } else {
                drawing = false
            }
        }
        context.stroke(path, with: .color(.white.opacity(front ? 0.22 : 0.1)), style: StrokeStyle(lineWidth: 1, dash: [2, 5]))
    }

    private func drawRing(in context: inout GraphicsContext, k: Int, fraction: Double, center c: CGPoint, radius r: Double, spin: Double, front: Bool) {
        let scale = 1.04 + Double(k) * 0.045
        let steps = max(2, Int(ceil(160 * fraction)))
        // Left of centre, so short distances cross the near side.
        let start = -spin - 0.75
        var path = Path()
        var previous: SIMD3<Double>?
        for i in 0...steps {
            let a = start + Double(i) / Double(steps) * 2 * Double.pi * fraction
            let s = GlobeLand.orient(SIMD3(sin(a) * scale, 0, cos(a) * scale), spin: spin, tilt: Self.tilt, pitch: Self.pitch)
            if let p = previous, (p.z + s.z > 0) == front {
                path.move(to: CGPoint(x: c.x + p.x * r, y: c.y - p.y * r))
                path.addLine(to: CGPoint(x: c.x + s.x * r, y: c.y - s.y * r))
            }
            previous = s
        }
        let color = front ? accent.opacity(0.95 - Double(k) * 0.15) : Color.white.opacity(0.22)
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: front ? 2.6 : 1.4, lineCap: .round))

        if front, fraction < 1, let tip = previous, tip.z > 0 {
            var glow = context
            glow.addFilter(.shadow(color: accent, radius: 7))
            let point = CGPoint(x: c.x + tip.x * r, y: c.y - tip.y * r)
            glow.fill(Path(ellipseIn: CGRect(x: point.x - 3.2, y: point.y - 3.2, width: 6.4, height: 6.4)), with: .color(.white))
        }
    }

    private func drawOrbit(in context: inout GraphicsContext, center c: CGPoint, radius: Double, flat: Double, front: Bool) {
        var path = Path()
        let from = front ? 0.0 : Double.pi
        for i in 0...60 {
            let a = from + Double(i) / 60 * Double.pi
            let point = CGPoint(x: c.x + radius * cos(a), y: c.y + radius * flat * sin(a))
            if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        context.stroke(path, with: .color(.white.opacity(0.16)), style: StrokeStyle(lineWidth: 1, dash: [3, 6]))
    }

    private func drawMoon(in context: inout GraphicsContext, at p: CGPoint, radius r: Double) {
        let rect = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        context.fill(Path(ellipseIn: rect), with: .radialGradient(
            Gradient(colors: [Color(white: 0.94), Color(white: 0.66), Color(white: 0.25)]),
            center: CGPoint(x: p.x - r * 0.45, y: p.y - r * 0.4), startRadius: r * 0.1, endRadius: r * 1.1))
        for (dx, dy, cr) in [(-0.3, -0.25, 0.22), (0.25, 0.1, 0.16), (-0.05, 0.35, 0.12), (0.35, -0.35, 0.1)] {
            let crater = CGRect(x: p.x + dx * r - cr * r, y: p.y + dy * r - cr * r, width: cr * r * 2, height: cr * r * 2)
            context.fill(Path(ellipseIn: crater), with: .color(Color(white: 0.24).opacity(0.35)))
        }
    }

    private func fract(_ x: Double) -> Double { x - floor(x) }
}

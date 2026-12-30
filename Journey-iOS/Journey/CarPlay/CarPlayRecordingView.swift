// The pages of the car's recording screen, laid out like the watch's.

import SwiftUI

struct CarPlayRecordingView: View {
    let model: CarPlayRecordingModel

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch model.page {
            case .stats:
                CarPlayStatsView(stats: model.stats, hidesSignal: model.signalFader.isHidden)
            case .map:
                CarPlayMapView(route: model.route, position: model.position, showsWholeRoute: model.showsWholeRoute)
                    .ignoresSafeArea()
            case .compass:
                CarPlayCompassView(heading: model.heading)
            }
        }
    }
}

// MARK: - Stats

struct CarPlayStatsView: View {
    let stats: CarPlayLiveStats
    var hidesSignal = false

    var body: some View {
        CarPlayScaled { scale, _ in
            VStack(spacing: 0) {
                CarPlaySignalBars(strength: stats.signal, scale: scale)
                    .modifier(CarPlayFade(isHidden: hidesSignal))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(stats.caption.isEmpty ? " " : stats.caption)
                    .font(.system(size: 16 * scale))
                    .foregroundStyle(CarPlayTheme.place)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)

                Spacer(minLength: 0)
                VStack(spacing: -6 * scale) {
                    bigStat(stats.distance, size: 62 * scale)
                    bigStat(stats.speed, size: 62 * scale)
                }
                Spacer(minLength: 0)

                HStack(alignment: .bottom) {
                    smallStat(stats.elevation, label: "Elevation", alignment: .leading, scale: scale)
                    Spacer(minLength: 8)
                    smallStat(stats.time, label: "Total Time", alignment: .trailing, scale: scale)
                }
            }
            .padding(.horizontal, 14 * scale)
            .padding(.vertical, 10 * scale)
        }
    }

    private func bigStat(_ stat: CarPlayLiveStats.Stat, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(stat.value)
                .font(.system(size: size, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .minimumScaleFactor(0.5)
            Text(stat.unit)
                .font(.system(size: size / 3, weight: .bold))
                .foregroundStyle(CarPlayTheme.caption)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    private func smallStat(_ value: String, label: String, alignment: HorizontalAlignment, scale: CGFloat) -> some View {
        VStack(alignment: alignment, spacing: 0) {
            Text(value)
                .font(.system(size: 27 * scale))
                .monospacedDigit()
                .foregroundStyle(.white)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 14 * scale))
                .foregroundStyle(CarPlayTheme.caption)
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

private struct CarPlaySignalBars: View {
    let strength: Int
    let scale: CGFloat

    var body: some View {
        HStack(alignment: .bottom, spacing: 3 * scale) {
            ForEach(0..<4) { index in
                RoundedRectangle(cornerRadius: 2 * scale)
                    .fill(index < strength ? CarPlayTheme.accent : CarPlayTheme.roundButton)
                    .frame(width: 6 * scale, height: CGFloat(index + 1) * 5.5 * scale)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("GPS signal, \(strength) of 4 bars")
    }
}

/// Fades its content in and out. Core Animation does it, because SwiftUI's animations stand still in
/// CarPlay's window.
private struct CarPlayFade: ViewModifier {
    let isHidden: Bool

    func body(content: Content) -> some View {
        content
            .overlay { CarPlayFadeCover(isCovering: isHidden) }
            .accessibilityHidden(isHidden)
    }
}

/// Black like the screen, so covering something looks like fading it out.
private struct CarPlayFadeCover: UIViewRepresentable {
    private static let duration: CFTimeInterval = 1

    let isCovering: Bool

    func makeUIView(context: Context) -> UIView {
        let cover = UIView()
        cover.backgroundColor = .black
        cover.layer.opacity = isCovering ? 1 : 0
        return cover
    }

    func updateUIView(_ cover: UIView, context: Context) {
        let opacity: Float = isCovering ? 1 : 0
        guard cover.layer.opacity != opacity else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = cover.layer.presentation()?.opacity ?? cover.layer.opacity
        fade.toValue = opacity
        fade.duration = Self.duration
        cover.layer.opacity = opacity
        cover.layer.add(fade, forKey: "fade")
    }
}

// MARK: - Compass

struct CarPlayCompassView: View {
    private static let cardinals: [(degrees: Double, name: String)] = [(0, "N"), (90, "E"), (180, "S"), (270, "W")]

    /// Nil until the car has moved.
    let heading: Double?

    static func isAligned(_ heading: Double, with bearing: Double) -> Bool {
        abs((heading - bearing + 540).truncatingRemainder(dividingBy: 360) - 180) <= 10
    }

    var body: some View {
        CarPlayScaled { scale, _ in
            let isAligned = heading.map { heading in
                Self.cardinals.contains { Self.isAligned(heading, with: $0.degrees) }
            } ?? false
            VStack(spacing: 6 * scale) {
                dial(isAligned: isAligned, scale: scale)
                Text(heading.map { CarPlayLiveStats.headingText($0) } ?? "Start moving")
                    .font(.system(size: 26 * scale, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            .padding(.vertical, 8 * scale)
        }
    }

    private func dial(isAligned: Bool, scale: CGFloat) -> some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2

            func point(at bearing: Double, distance: Double) -> CGPoint {
                let angle = (bearing - (heading ?? 0) - 90) * .pi / 180
                return CGPoint(x: center.x + cos(angle) * distance, y: center.y + sin(angle) * distance)
            }

            for index in 0..<24 {
                let bearing = Double(index) * 15
                let isLit = index % 6 == 0 && heading.map { Self.isAligned($0, with: bearing) } == true
                var tick = Path()
                tick.move(to: point(at: bearing, distance: radius - 10 * scale))
                tick.addLine(to: point(at: bearing, distance: radius - scale))
                context.stroke(
                    tick, with: .color(isLit ? CarPlayTheme.aligned : CarPlayTheme.tick), lineWidth: 3 * scale
                )
            }
            for cardinal in Self.cardinals {
                let label = Text(cardinal.name)
                    .font(.system(size: 22 * scale, weight: .semibold))
                    .foregroundStyle(.white)
                context.draw(label, at: point(at: cardinal.degrees, distance: radius - 41 * scale))
            }
            // Between the ticks and the letters, which sit far enough in to turn past below it.
            let pointer = Text(Image(systemName: "triangle.fill"))
                .font(.system(size: 16 * scale))
                .foregroundStyle(isAligned ? CarPlayTheme.aligned : CarPlayTheme.pointer)
            context.draw(pointer, at: CGPoint(x: center.x, y: center.y - radius + 21 * scale))
            let dot = CGRect(x: center.x - 7 * scale, y: center.y - 7 * scale, width: 14 * scale, height: 14 * scale)
            context.fill(Path(ellipseIn: dot), with: .color(CarPlayTheme.aligned))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

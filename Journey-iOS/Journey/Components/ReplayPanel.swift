// Controls for a journey replay: live stats, a chart to scrub, speed and follow.

import SwiftUI

struct ReplayPanel: View {
    let player: ReplayPlayer
    let camera: ReplayCamera
    let canFollow: Bool
    let onToggleFollow: () -> Void

    @State private var chosenMetric: ReplayMetric?

    private var metric: ReplayMetric? { chosenMetric ?? player.defaultMetric }

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 14) {
                ReplayPlayButton(player: player)
                ReplayStats(player: player)
            }

            ReplayScrubber(player: player, metric: metric)

            HStack(spacing: 8) {
                if player.charts.count > 1 {
                    toolButton(isOn: false) {
                        chosenMetric = metric == .elevation ? .speed : .elevation
                    } label: {
                        Text(metric == .elevation ? "Elevation" : "Speed")
                    }
                    .accessibilityHint("Switches the chart")
                }

                Spacer(minLength: 0)

                ForEach([1.0, 2.0, 4.0], id: \.self) { rate in
                    toolButton(isOn: player.rate == rate) {
                        player.rate = rate
                    } label: {
                        Text("\(Int(rate))×")
                    }
                    .accessibilityLabel("\(Int(rate)) times speed")
                }

                Spacer(minLength: 0)

                if canFollow {
                    toolButton(isOn: camera == .follow, action: onToggleFollow) {
                        Image(systemName: camera == .follow ? "location.fill" : "location")
                    }
                    .accessibilityLabel("Follow the marker")
                }
            }
        }
        .padding(16)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func toolButton<Content: View>(
        isOn: Bool,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Content
    ) -> some View {
        Button(action: action) {
            label()
                .font(.montserrat(size: 13, weight: .semibold))
                .foregroundStyle(isOn ? Color.black : Color.white.opacity(0.8))
                .frame(minWidth: 28)
                .padding(.horizontal, 10)
                .frame(height: 36)
                .background(Capsule().fill(isOn ? AppConstants.journeyGreen : Color.white.opacity(0.1)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct ReplayPlayButton: View {
    let player: ReplayPlayer

    private var icon: String {
        if player.isPlaying { return "pause.fill" }
        return player.hasEnded ? "arrow.counterclockwise" : "play.fill"
    }

    private var label: String {
        if player.isPlaying { return "Pause" }
        return player.hasEnded ? "Play again" : "Play"
    }

    var body: some View {
        Button {
            player.togglePlaying()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.black)
                .frame(width: 46, height: 46)
                .background(Circle().fill(AppConstants.journeyGreen))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

private struct ReplayStats: View {
    let player: ReplayPlayer

    @AppStorage(AppConstants.useMetricUnitsKey) private var useMetricUnits = false

    var body: some View {
        let sample = player.sample

        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if player.timeline.hasClock {
                Text(ReplayClock.text(for: sample.time))
                    .font(.montserrat(size: 16, weight: .bold))
                    .foregroundStyle(.white)
            }
            if player.timeline.hasSpeed {
                stat(
                    sample.speedMph.map { JourneyUnits.speed(fromMph: $0, useMetric: useMetricUnits) },
                    unit: JourneyUnits.speedUnit(useMetric: useMetricUnits)
                )
            }
            stat(
                JourneyUnits.distance(fromMiles: sample.miles, useMetric: useMetricUnits),
                decimals: 1,
                unit: JourneyUnits.distanceUnit(useMetric: useMetricUnits)
            )
            if player.timeline.hasElevation {
                stat(
                    sample.elevationMeters.map { JourneyUnits.elevation(fromMeters: $0, useMetric: useMetricUnits) },
                    unit: JourneyUnits.elevationUnit(useMetric: useMetricUnits)
                )
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func stat(_ value: Double?, decimals: Int = 0, unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value.map { String(format: "%.\(decimals)f", $0) } ?? "\u{2014}")
                .font(.montserrat(size: 16, weight: .bold))
                .foregroundStyle(.white)
            Text(unit)
                .font(.montserrat(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
        }
    }
}

private enum ReplayClock {
    private static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    static func text(for time: TimeInterval) -> String {
        formatter.string(from: Date(timeIntervalSince1970: time))
    }
}

private struct ReplayScrubber: View {
    let player: ReplayPlayer
    let metric: ReplayMetric?

    @AppStorage(AppConstants.useMetricUnitsKey) private var useMetricUnits = false
    @GestureState private var isDragging = false

    private var heights: [Double] {
        metric.flatMap { player.charts[$0] } ?? [0.5, 0.5]
    }

    private var spokenPosition: String {
        let sample = player.sample
        let distance = JourneyUnits.distance(fromMiles: sample.miles, useMetric: useMetricUnits)
        let place = String(format: "%.1f ", distance) + JourneyUnits.distanceUnit(useMetric: useMetricUnits)
        return player.timeline.hasClock ? "\(ReplayClock.text(for: sample.time)), \(place)" : place
    }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let position = size.width * CGFloat(player.progress)

            ZStack(alignment: .topLeading) {
                ReplayChartShape(heights: heights)
                    .fill(Color.white.opacity(0.22))
                ReplayChartShape(heights: heights)
                    .fill(AppConstants.journeyGreen)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: position)
                    }
                ForEach(player.moments) { moment in
                    Circle()
                        .fill(Color.white)
                        .frame(width: 7, height: 7)
                        .shadow(color: .black.opacity(0.6), radius: 1.5)
                        .position(x: size.width * CGFloat(moment.elapsed / player.timeline.duration), y: size.height - 7)
                }
                Capsule()
                    .fill(Color.white)
                    .frame(width: 3)
                    .offset(x: position - 1.5)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isDragging) { _, dragging, _ in dragging = true }
                    .onChanged { drag in
                        player.isScrubbing = true
                        player.seek(to: Double(drag.location.x / max(size.width, 1)) * player.timeline.duration)
                    }
                    .onEnded { _ in player.isScrubbing = false }
            )
        }
        .frame(height: 48)
        // A cancelled drag never reaches onEnded.
        .onChange(of: isDragging) { _, dragging in
            if !dragging { player.isScrubbing = false }
        }
        .accessibilityElement()
        .accessibilityLabel("Position in the journey")
        .accessibilityValue(spokenPosition)
        .accessibilityAdjustableAction { direction in
            let step = player.timeline.duration / 20
            switch direction {
            case .increment: player.seek(to: player.elapsed + step)
            case .decrement: player.seek(to: player.elapsed - step)
            @unknown default: break
            }
        }
    }
}

private struct ReplayChartShape: Shape {
    let heights: [Double]

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard heights.count > 1 else { return path }
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for (i, height) in heights.enumerated() {
            path.addLine(to: CGPoint(
                x: rect.minX + rect.width * CGFloat(i) / CGFloat(heights.count - 1),
                y: rect.maxY - 3 - (rect.height - 7) * CGFloat(height)
            ))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

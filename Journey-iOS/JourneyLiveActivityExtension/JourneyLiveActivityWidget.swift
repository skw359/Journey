import ActivityKit
import WidgetKit
import SwiftUI

struct JourneyLiveActivityWidget: Widget {
    private let accent = Color(red: 0, green: 214 / 255, blue: 126 / 255)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: JourneyLiveActivityAttributes.self) { context in
            FamilyView {
                SmallRecordingView(state: context.state)
            } medium: {
                lockScreenContent(for: context).padding(18)
            }
                .activityBackgroundTint(.black)
                .activitySystemActionForegroundColor(accent)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    expandedMetric(
                        title: "DISTANCE",
                        value: formattedDistance(context.state.distance)
                    )
                }
                DynamicIslandExpandedRegion(.trailing) {
                    expandedMetric(
                        title: "SPEED",
                        value: "\(context.state.speed) \(context.state.speedUnit)"
                    )
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(spacing: 4) {
                        HStack(spacing: 6) {
                            Image(systemName: "record.circle.fill")
                                .foregroundStyle(accent)
                            Text("Recording")
                                .font(.system(size: 13, weight: .semibold))
                        }
                        Text(timerInterval: context.state.startedAt...Date(), countsDown: false)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        if let statusText = context.state.statusText {
                            Text(statusText)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.white.opacity(0.9))
                                .lineLimit(1)
                        }
                        Spacer()
                        Text("\(context.state.pointCount) pts")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(accent)
                    }
                }
            } compactLeading: {
                Image(systemName: "record.circle.fill")
                    .foregroundStyle(accent)
            } compactTrailing: {
                Text(compactDistance(context.state.distance) + (context.state.useMetric == true ? "km" : "m"))
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
            } minimal: {
                Image(systemName: "record.circle.fill")
                    .foregroundStyle(accent)
            }
            .keylineTint(accent)
        }
        .supplementalActivityFamilies([.small])
    }

    @ViewBuilder
    private func lockScreenContent(
        for context: ActivityViewContext<JourneyLiveActivityAttributes>
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Journey")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(accent)
                    if let statusText = context.state.statusText {
                        Text(statusText)
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                Spacer()
                Text(timerInterval: context.state.startedAt...Date(), countsDown: false)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .monospacedDigit()
            }

            HStack(spacing: 12) {
                lockMetric(title: "Distance", value: formattedDistance(context.state.distance))
                lockMetric(title: "Speed", value: "\(context.state.speed) \(context.state.speedUnit)")
                lockMetric(title: "Points", value: "\(context.state.pointCount)")
            }
        }
    }

    @ViewBuilder
    private func lockMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(accent)
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.08))
        )
    }

    @ViewBuilder
    private func expandedMetric(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(accent)
            Text(value)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }

    private func formattedDistance(_ distance: Double) -> String {
        switch distance {
        case 1000...:
            return distance.formatted(.number.precision(.fractionLength(0)))
        case 10...:
            return distance.formatted(.number.precision(.fractionLength(1)))
        default:
            return distance.formatted(.number.precision(.fractionLength(2)))
        }
    }

    private func compactDistance(_ distance: Double) -> String {
        if distance >= 100 {
            return "\(Int(distance.rounded()))"
        }
        if distance >= 10 {
            return distance.formatted(.number.precision(.fractionLength(1)))
        }
        return distance.formatted(.number.precision(.fractionLength(2)))
    }
}

/// The CarPlay Dashboard and the watch's Smart Stack use the small size; the iPhone uses medium.
private struct FamilyView<Small: View, Medium: View>: View {
    @Environment(\.activityFamily) private var family
    @ViewBuilder let small: Small
    @ViewBuilder let medium: Medium

    var body: some View {
        if family == .small { small } else { medium }
    }
}

/// Laid out like the watch app's recording page: distance and speed large, then the time.
private struct SmallRecordingView: View {
    let state: JourneyLiveActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ViewThatFits(in: .horizontal) {
                stats(size: 38)
                stats(size: 30)
                stats(size: 24)
                stats(size: 19)
            }
            HStack(spacing: 5) {
                Circle().fill(accent).frame(width: 8, height: 8)
                Text(timerInterval: state.startedAt...Date.distantFuture, countsDown: false)
                    .monospacedDigit()
                if let status = state.statusText {
                    Text(status).foregroundStyle(.white.opacity(0.7))
                }
            }
            .font(.system(.headline, design: .rounded))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func stats(size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: size / 3) {
            stat(state.distance.formatted(.number.precision(.fractionLength(state.distance < 100 ? 1 : 0))),
                 unit: state.distanceUnit, size: size)
            stat("\(state.speed)", unit: state.speedUnit, size: size)
        }
    }

    private func stat(_ value: String, unit: String, size: CGFloat) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.system(size: size, weight: .bold, design: .rounded)).monospacedDigit()
            Text(unit).font(.system(size: max(size * 0.38, 11), weight: .bold)).foregroundStyle(accent)
        }
        .lineLimit(1)
    }
}

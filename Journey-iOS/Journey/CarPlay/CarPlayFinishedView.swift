// The car's summary after a journey, like the watch's. Tapping anywhere closes it.

import SwiftUI

struct CarPlayFinishedPage: View {
    let finished: FinishedJourney
    let finisher: JourneyFinisher
    @AppStorage(AppConstants.useMetricUnitsKey) private var useMetric = false

    var body: some View {
        CarPlayFinishedView(
            metrics: finished.metrics, uploadState: finisher.finishedJourney?.uploadState ?? finished.uploadState,
            useMetric: useMetric
        )
    }
}

struct CarPlayFinishedView: View {
    let metrics: RecordingCaption.Metrics
    let uploadState: FinishedJourney.UploadState
    let useMetric: Bool

    static func status(_ state: FinishedJourney.UploadState) -> String {
        switch state {
        case .saving: "Saving…"
        case .saved: "Saved"
        case .notSaved: "Not added by the server"
        case .failed: "Kept safe, will upload later"
        }
    }

    var body: some View {
        CarPlayScaled { scale, size in
            let speedUnit = JourneyUnits.speedUnit(useMetric: useMetric)
            VStack(spacing: 0) {
                Text(Self.status(uploadState))
                    .font(.system(size: 15 * scale))
                    .foregroundStyle(CarPlayTheme.place)
                Spacer(minLength: 0)
                stat(
                    CarPlayLiveStats.distance(miles: metrics.distanceMiles, useMetric: useMetric).value,
                    label: useMetric ? "Kilometers Traveled" : "Miles Traveled", size: 56 * scale, scale: scale
                )
                Spacer(minLength: 0)
                HStack(spacing: 8 * scale) {
                    stat(speed(metrics.topSpeedMph), label: "Top \(speedUnit)", size: 28 * scale, scale: scale)
                    stat(speed(metrics.averageSpeedMph), label: "AVG \(speedUnit)", size: 28 * scale, scale: scale)
                    stat(DurationFormatter.format(metrics.totalSeconds), label: "Total Time", size: 28 * scale, scale: scale)
                }
                Spacer(minLength: 0)
                CarPlayWideButton(title: "Done", scale: scale)
                    .frame(width: min(size.width * 0.8, 420 * scale), height: 46 * scale)
            }
            .padding(.horizontal, 14 * scale)
            .padding(.vertical, 10 * scale)
        }
    }

    private func speed(_ mph: Double) -> String { CarPlayLiveStats.speed(mph: mph, useMetric: useMetric).value }

    private func stat(_ value: String, label: String, size: CGFloat, scale: CGFloat) -> some View {
        VStack(spacing: 0) {
            Text(value)
                .font(.system(size: size, weight: size > 40 * scale ? .bold : .regular))
                .monospacedDigit()
                .foregroundStyle(.white)
                .minimumScaleFactor(0.6)
            Text(label)
                .font(.system(size: 14 * scale))
                .foregroundStyle(CarPlayTheme.accent)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

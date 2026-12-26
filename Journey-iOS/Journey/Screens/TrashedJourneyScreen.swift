// A look at a deleted journey before restoring it or deleting it for good.

import SwiftUI

struct TrashedJourneyScreen: View {
    let journey: TrashedJourney
    let isBusy: Bool
    let onRestore: () -> Void
    let onDelete: () -> Void

    @AppStorage(AppConstants.useMetricUnitsKey) private var useMetricUnits = false
    @State private var detail: JourneyDetail?
    @State private var loadError: String?

    private static let statColumns = [GridItem(.adaptive(minimum: 96), spacing: 16, alignment: .topLeading)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                routeMap

                VStack(alignment: .leading, spacing: 8) {
                    Text(journey.displayName)
                        .font(.montserrat(size: 26, weight: .heavy))
                        .foregroundStyle(.white)
                    if let start = journey.startDate {
                        Text(start.formatted(date: .long, time: .shortened))
                            .font(.montserrat(size: 13))
                            .foregroundStyle(AppConstants.secondaryText)
                    }
                    Text([journey.reason, journey.timeLeft()].compactMap { $0 }.joined(separator: " \u{2022} "))
                        .font(.montserrat(size: 13, weight: .medium))
                        .foregroundStyle(.orange)
                }

                LazyVGrid(columns: Self.statColumns, alignment: .leading, spacing: 20) {
                    ForEach(stats) { StoryStatCell(stat: $0) }
                }

                if let mediaNote {
                    Label(mediaNote, systemImage: "photo.on.rectangle")
                        .font(.montserrat(size: 13))
                        .foregroundStyle(AppConstants.secondaryText)
                }

                VStack(spacing: 12) {
                    Button(action: onRestore) {
                        Text("Restore Journey")
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)

                    Button(role: .destructive, action: onDelete) {
                        Text("Delete Permanently")
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .buttonStyle(.bordered)
                    .tint(AppConstants.redAction)
                }
                .font(.montserrat(size: 16, weight: .semibold))
                .buttonBorderShape(.capsule)
                .disabled(isBusy)
            }
            .padding(20)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isBusy {
                ToolbarItem(placement: .topBarTrailing) { ProgressView() }
            }
        }
        .task { await load() }
    }

    private var routeMap: some View {
        ZStack {
            AppConstants.darkCardBackground
            if let detail, detail.routeCoordinates.count >= 2 {
                JourneyRouteSnapshotView(journeyID: journey.id, coordinates: detail.routeCoordinates)
            } else if detail != nil {
                note("No route was saved for this journey.")
            } else if let loadError {
                note(loadError)
            } else {
                ProgressView()
            }
        }
        .frame(height: 260)
        .clipShape(RoundedRectangle(cornerRadius: JourneyCardView.cornerRadius, style: .continuous))
        .accessibilityHidden(loadError == nil)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.montserrat(size: 13))
            .foregroundStyle(AppConstants.secondaryText)
            .multilineTextAlignment(.center)
            .padding()
    }

    private var stats: [StoryStat] {
        var stats = [
            StoryStat(label: "Distance",
                      value: DistanceFormatter.format(journey.distanceMiles, useMetric: useMetricUnits),
                      unit: DistanceFormatter.unit(useMetric: useMetricUnits)),
            StoryStat(label: "Duration", value: DurationFormatter.formatReadable(compact: journey.duration))
        ]
        if let detail {
            stats.append(StoryStat(
                label: "Top Speed",
                value: "\(Int(JourneyUnits.speed(fromMph: detail.topSpeedDouble, useMetric: useMetricUnits).rounded()))",
                unit: JourneyUnits.speedUnit(useMetric: useMetricUnits)
            ))
        }
        return stats
    }

    /// The server doesn't serve a journey's photos while it's deleted.
    private var mediaNote: String? {
        guard let media = detail?.photos, !media.isEmpty else { return nil }
        let videos = media.filter(\.isVideo).count
        return "\(JourneyPhoto.describeCounts(photos: media.count - videos, videos: videos)) will come back if you restore it."
    }

    private func load() async {
        guard detail == nil else { return }
        do {
            detail = try await APIService.shared.fetchTrashDetail(id: journey.id)
            loadError = nil
        } catch {
            guard !Task.isCancelled else { return }
            loadError = error.localizedDescription
        }
    }
}

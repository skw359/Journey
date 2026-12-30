import AVKit
import SwiftUI

struct ReplayExportScreen: View {
    let detail: JourneyDetail
    let photos: [JourneyPhoto]

    @AppStorage(AppConstants.useMetricUnitsKey) private var useMetricUnits = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var exporter = ReplayClipExporter()
    @State private var track: JourneyDetail?
    @State private var timeline: ReplayTimeline?
    @State private var visiblePhotos: [JourneyPhoto] = []
    @State private var length = 30
    @State private var hideMeters = 400
    @State private var includePhotos = true
    @State private var player: AVPlayer?

    private var title: String { detail.name ?? "Journey" }
    private var lengths: [Int] { timeline.map { ReplayClip.lengths(for: $0) } ?? [15, 30] }

    var body: some View {
        VStack(spacing: 16) {
            header
            preview
            controls
                .frame(maxWidth: 480)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .background(Color.black.ignoresSafeArea())
        .foregroundStyle(.white)
        .tint(AppConstants.journeyGreen)
        .environment(\.colorScheme, .dark)
        .task { await loadTrack() }
        .onChange(of: hideMeters) { rebuild() }
        .onChange(of: length) { showPreview() }
        .onChange(of: includePhotos) { showPreview() }
        .onChange(of: exporter.isWorking) { _, isWorking in
            UIApplication.shared.isIdleTimerDisabled = isWorking
        }
        .onChange(of: exporter.phase) { _, phase in
            if case .done(let url) = phase {
                player = AVPlayer(url: url)
                if !reduceMotion { player?.play() }
            } else if player != nil {
                player?.pause()
                player = nil
            }
        }
        // The map and the video encoder both stop in the background.
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                exporter.stop(because: "The video stopped because Journey left the screen. Keep it open until the video is ready.")
            }
        }
        .onDisappear {
            exporter.stop()
            player?.pause()
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Close")
            Text("Replay Video")
                .font(.montserrat(size: 17, weight: .bold))
            Spacer(minLength: 0)
        }
        .padding(.top, 6)
    }

    private var preview: some View {
        ZStack {
            ReplayClipPreview(stage: exporter.stage)
                .accessibilityHidden(true)
            if let player {
                VideoPlayer(player: player)
            } else if track == nil {
                Color.black
                ProgressView()
            } else if timeline == nil {
                Color.black
                Text("This journey is too short to hide its start and end.")
                    .font(.montserrat(size: 14, weight: .medium))
                    .multilineTextAlignment(.center)
                    .padding(24)
            } else if exporter.isWorking, reduceMotion {
                Color.black
                ProgressView()
            }
        }
        .aspectRatio(ReplayClip.size.width / ReplayClip.size.height, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var controls: some View {
        switch exporter.phase {
        case .ready:
            options
        case .failed(let message):
            Text(message)
                .font(.montserrat(size: 13, weight: .medium))
                .foregroundStyle(AppConstants.redAction)
                .multilineTextAlignment(.center)
            options
        case .loadingPhotos:
            progress(nil, label: "Loading photos…")
        case .drawing(let share):
            progress(share, label: "Making your video… \(Int(share * 100))%")
        case .done(let url):
            finished(url)
        }
    }

    private var options: some View {
        VStack(spacing: 12) {
            Picker("Length", selection: $length) {
                ForEach(lengths, id: \.self) { Text("\($0) sec").tag($0) }
            }
            .pickerStyle(.segmented)

            HStack {
                Text("Hide start and end")
                Spacer()
                Picker("Hide start and end", selection: $hideMeters) {
                    Text(useMetricUnits ? "At least 400 m" : "At least ¼ mile").tag(400)
                    Text(useMetricUnits ? "At least 800 m" : "At least ½ mile").tag(800)
                    Text(useMetricUnits ? "At least 1.6 km" : "At least 1 mile").tag(1600)
                    Text("Show full route").tag(0)
                }
                .labelsHidden()
            }
            if !photos.isEmpty {
                Toggle("Include photos", isOn: $includePhotos)
            }
            if hideMeters == 0 {
                Text("The video will show exactly where this journey began and ended.")
                    .font(.montserrat(size: 12))
                    .foregroundStyle(AppConstants.redAction)
            }

            Button {
                guard let timeline else { return }
                exporter.export(timeline, title: title, photos: includePhotos ? visiblePhotos : [], length: length)
            } label: {
                Text("Create Video")
                    .font(.montserrat(size: 16, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .disabled(timeline == nil)
        }
        .font(.montserrat(size: 15, weight: .medium))
    }

    private func progress(_ share: Double?, label: String) -> some View {
        VStack(spacing: 12) {
            ProgressView(value: share)
                .progressViewStyle(.linear)
            Text(label)
                .font(.montserrat(size: 15, weight: .semibold))
                .monospacedDigit()
            Text("Keep Journey open until it's ready.")
                .font(.montserrat(size: 13))
                .foregroundStyle(AppConstants.secondaryText)
            Button("Cancel") { exporter.stop() }
                .font(.montserrat(size: 15, weight: .semibold))
                .buttonStyle(.glass)
        }
    }

    private func finished(_ url: URL) -> some View {
        VStack(spacing: 12) {
            if exporter.missingPhotos > 0 {
                Text("\(exporter.missingPhotos) photo\(exporter.missingPhotos == 1 ? "" : "s") couldn't be loaded, so the video leaves \(exporter.missingPhotos == 1 ? "it" : "them") out.")
                    .font(.montserrat(size: 12))
                    .foregroundStyle(AppConstants.secondaryText)
                    .multilineTextAlignment(.center)
            }
            ShareLink(item: url, preview: SharePreview(title)) {
                Label("Share Video", systemImage: "square.and.arrow.up")
                    .font(.montserrat(size: 16, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            Button("Change Options", action: showPreview)
                .font(.montserrat(size: 15, weight: .semibold))
                .buttonStyle(.glass)
        }
    }

    private func loadTrack() async {
        guard track == nil else { return }
        let finer = try? await APIService.shared.fetchJourneyDetail(id: detail.id, maxPoints: ReplayScreen.trackPoints)
        guard !Task.isCancelled else { return }
        track = finer ?? detail
        rebuild()
    }

    private func rebuild() {
        guard let track else { return }
        let ends = HiddenEnds(route: track.routeCoordinates, meters: Double(hideMeters))
        timeline = ReplayTimeline(detail: track, hiding: ends)
        visiblePhotos = photos.filter(ends.allows)
        if !lengths.contains(length) { length = lengths[lengths.count - 1] }
        showPreview()
    }

    private func showPreview() {
        guard let timeline else { return }
        exporter.preview(timeline, title: title, length: length)
    }
}

private struct ReplayClipPreview: UIViewRepresentable {
    let stage: ReplayClipStage

    func makeUIView(context: Context) -> Holder { Holder(stage: stage) }
    func updateUIView(_ holder: Holder, context: Context) {}

    // The stage keeps its full size, so the video is sharp however small the preview is.
    final class Holder: UIView {
        private let stage: ReplayClipStage

        init(stage: ReplayClipStage) {
            self.stage = stage
            super.init(frame: .zero)
            addSubview(stage)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            let scale = max(0.01, bounds.width / ReplayClip.size.width)
            stage.transform = CGAffineTransform(scaleX: scale, y: scale)
            stage.center = CGPoint(x: bounds.midX, y: bounds.midY)
        }
    }
}

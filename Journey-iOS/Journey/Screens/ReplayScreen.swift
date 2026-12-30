// Full-screen journey replay.

import SwiftUI

struct ReplayScreen: View {
    let detail: JourneyDetail
    let store: JourneyDetailStore

    static let trackPoints = 4000

    @State private var player: ReplayPlayer?
    @State private var camera = ReplayCamera.wholeRoute
    @State private var isTilted = false
    @AppStorage(AppConstants.replayIn3DKey) private var prefers3D = false
    @State private var panelHeight: CGFloat = 180
    @State private var viewerItem: ViewerItem?
    @State private var showExport = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct ViewerItem: Identifiable {
        let id: String
    }

    private var photos: [JourneyPhoto] {
        store.detail(detail.id)?.photos ?? []
    }

    var body: some View {
        GeometryReader { proxy in
            let safeArea = proxy.safeAreaInsets

            ZStack {
                Color.black.ignoresSafeArea()

                if let player {
                    ReplayMapLayer(
                        player: player,
                        camera: camera,
                        isTilted: isTilted,
                        insets: UIEdgeInsets(
                            top: safeArea.top + 76,
                            left: 40,
                            bottom: safeArea.bottom + panelHeight + 40,
                            right: 40
                        ),
                        reduceMotion: reduceMotion,
                        onUserGesture: { if camera != .free { camera = .free } },
                        onOpenPhoto: { id in
                            player.pause()
                            viewerItem = ViewerItem(id: id)
                        }
                    )
                    .ignoresSafeArea()
                    .accessibilityLabel("Map of the journey")

                    VStack(spacing: 0) {
                        header

                        Spacer()

                        ReplayPanel(
                            player: player,
                            camera: camera,
                            canFollow: !reduceMotion,
                            onToggleFollow: { camera = camera == .follow ? .wholeRoute : .follow }
                        )
                        .frame(maxWidth: 560)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                            panelHeight = height
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                    }
                    .onChange(of: player.isPlaying, initial: true) { _, isPlaying in
                        UIApplication.shared.isIdleTimerDisabled = isPlaying
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .fullScreenCover(item: $viewerItem) { item in
            JourneyMediaViewer(journeyID: detail.id, store: store, startID: item.id)
        }
        .fullScreenCover(isPresented: $showExport) {
            ReplayExportScreen(detail: detail, photos: photos.filter { $0.previewFilename != nil })
        }
        .onChange(of: photos) { _, photos in
            player?.setPhotos(photos)
        }
        .task {
            await start()
        }
        .onDisappear {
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
                    .foregroundStyle(.white)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel("Close replay")

            Text(detail.name ?? "Journey")
                .font(.montserrat(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .shadow(color: .black.opacity(0.6), radius: 6)

            Spacer(minLength: 0)

            if let player {
                Button {
                    player.pause()
                    showExport = true
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("Share as video")

                Button(action: toggle3D) {
                    Text("3D")
                        .font(.montserrat(size: 13, weight: .bold))
                        .foregroundStyle(isTilted ? AppConstants.journeyGreen : .white)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .accessibilityLabel("3D view")
                .accessibilityAddTraits(isTilted ? .isSelected : [])
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    private func toggle3D() {
        isTilted.toggle()
        prefers3D = isTilted
        if reduceMotion || (!isTilted && camera == .free) {
            camera = .wholeRoute
        } else if isTilted {
            camera = .follow
        }
    }

    // The loaded detail is a 200-point preview; start with it and swap in the finer track.
    private func start() async {
        guard player == nil, let timeline = ReplayTimeline(detail: detail) else { return }
        let player = ReplayPlayer(timeline: timeline, photos: photos)
        if prefers3D, !reduceMotion {
            isTilted = true
            camera = .follow
        }
        self.player = player
        if !reduceMotion { player.play() }

        guard let track = try? await APIService.shared.fetchJourneyDetail(id: detail.id, maxPoints: Self.trackPoints),
              !Task.isCancelled,
              let finer = ReplayTimeline(detail: track) else { return }
        player.replaceTimeline(finer)
    }
}

private struct ReplayMapLayer: View {
    let player: ReplayPlayer
    let camera: ReplayCamera
    let isTilted: Bool
    let insets: UIEdgeInsets
    let reduceMotion: Bool
    let onUserGesture: () -> Void
    let onOpenPhoto: (String) -> Void

    var body: some View {
        ReplayMapView(
            timeline: player.timeline,
            sample: player.sample,
            moment: player.moment,
            isPlaying: player.isPlaying,
            camera: camera,
            isTilted: isTilted,
            insets: insets,
            reduceMotion: reduceMotion,
            onUserGesture: onUserGesture,
            onOpenPhoto: onOpenPhoto
        )
    }
}

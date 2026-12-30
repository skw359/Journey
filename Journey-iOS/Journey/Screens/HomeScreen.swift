// Home screen with the live map and recording controls.

import SwiftUI
import MapKit
import PhotosUI

enum RecordingPhase: Equatable {
    case idle
    case recording
    case finished
}

struct FinishedJourney: Identifiable {
    enum UploadState: Equatable {
        case saving
        case saved
        case notSaved
        case failed
    }

    let id = UUID()
    let startedAt: Date
    let place: String
    let coordinates: [CLLocationCoordinate2D]
    let metrics: RecordingCaption.Metrics
    var attachedMedia: String?
    var journeyID: String?
    var uploadState: UploadState = .saving
}

struct HomeScreen: View {
    @Environment(LocationService.self) private var locationService
    @Environment(JourneyFinisher.self) private var journeyFinisher
    @Environment(JourneyAttachments.self) private var attachments
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @Binding var isLocked: Bool
    let isActive: Bool
    let detailStore: JourneyDetailStore
    let onViewJourney: (Date) -> Void
    let onViewUploads: () -> Void

    @State private var liveMapCameraMode: LiveMapCameraMode = .followUser
    @State private var showFullscreenMap = false
    @State private var showMediaPicker = false
    @State private var pickedMedia: [PhotosPickerItem] = []
    @State private var mediaPickerTripID: String?
    @State private var stopConfirmationStartedAt: Date?
    @State private var geocodingService = GeocodingService.shared
    @State private var panelHeight: CGFloat = 0

    @AppStorage(AppConstants.confirmBeforeStoppingKey) private var confirmBeforeStopping = true

    private let controlHeight: CGFloat = 62
    private let mapControlSize: CGFloat = 46
    private let mapControlSpacing: CGFloat = 10
    private let topInset: CGFloat = 8
    private let stopConfirmationTimeout: Duration = .seconds(5)
    private let stopConfirmationTapDelay: TimeInterval = 0.5

    private var isConfirmingStop: Bool {
        stopConfirmationStartedAt != nil
    }

    private var mapControlsHeight: CGFloat {
        let recordingHeight = phase == .recording ? mapControlSize + mapControlSpacing : 0
        return topInset + mapControlSize * 3 + mapControlSpacing + recordingHeight
    }

    private var phase: RecordingPhase {
        if locationService.isRecording { return .recording }
        return finishedJourney == nil ? .idle : .finished
    }

    private var finishedJourney: FinishedJourney? { journeyFinisher.finishedJourney }

    private var roadLabel: String { geocodingService.placeLabel }

    private var liveMetrics: RecordingCaption.Metrics { RecordingCaption.Metrics(live: locationService) }

    private var displayedRoute: [CLLocationCoordinate2D] {
        finishedJourney?.coordinates ?? locationService.routeCoordinates
    }

    private var mediaNote: String? {
        guard let finishedJourney else { return nil }
        switch finishedJourney.uploadState {
        case .saving, .failed:
            return finishedJourney.attachedMedia.map { "\($0) will upload after the journey." }
        case .notSaved:
            return finishedJourney.attachedMedia.map { "Your photo library still has the \($0) you added." }
        case .saved:
            guard let id = finishedJourney.journeyID else { return nil }
            if let label = detailStore.uploadingLabel(id) { return "Uploading \(label)..." }
            return detailStore.uploadError(id) == nil ? nil : "Some photos or videos couldn't be uploaded. View the journey for details."
        }
    }

    private var phaseAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.84)
    }

    var body: some View {
        GeometryReader { geo in
            let safeArea = geo.safeAreaInsets

            ZStack {
                Color.black.ignoresSafeArea()

                LiveMapView(
                    coordinates: displayedRoute,
                    userLocation: locationService.latestLocation?.coordinate,
                    cameraMode: liveMapCameraMode,
                    mapStyle: .standard,
                    isRecording: locationService.isRecording,
                    onUserInteraction: {
                        liveMapCameraMode = .manual
                    },
                    obscuredInsets: UIEdgeInsets(top: 0, left: 10, bottom: panelHeight + 12, right: 10),
                    overviewPadding: UIEdgeInsets(top: 40, left: 36, bottom: 60, right: 84),
                    compassTopInset: mapControlsHeight + 10
                )
                .ignoresSafeArea()

                scrims(in: geo.size, safeArea: safeArea)

                Group {
                    bottomPanel
                        .frame(maxHeight: .infinity, alignment: .bottom)

                    topOverlay
                        .frame(maxHeight: .infinity, alignment: .top)
                }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .animation(phaseAnimation, value: phase)
        .animation(phaseAnimation, value: isConfirmingStop)
        .animation(.smooth(duration: 0.3), value: finishedJourney?.uploadState)
        .task(id: isConfirmingStop) {
            guard isConfirmingStop, !voiceOverEnabled else { return }
            try? await Task.sleep(for: stopConfirmationTimeout)
            guard !Task.isCancelled else { return }
            stopConfirmationStartedAt = nil
        }
        .onChange(of: locationService.latestLocation) { _, newLocation in
            guard isActive, let location = newLocation else { return }
            geocodingService.updateLocation(location, speedMph: locationService.currentSpeedMph)
        }
        .onChange(of: locationService.isRecording) { _, isRecording in
            if isRecording {
                journeyFinisher.dismiss()
            } else {
                // Siri can stop a trip while the Stop button is asking for its second tap.
                stopConfirmationStartedAt = nil
            }
            liveMapCameraMode = finishedJourney == nil ? .followUser : .overview
        }
        .fullScreenCover(isPresented: $showFullscreenMap) {
            FullscreenMapScreen(
                coordinates: displayedRoute,
                userLocation: locationService.latestLocation?.coordinate,
                pointCount: finishedJourney?.metrics.pointCount ?? locationService.pointCount,
                distanceMiles: finishedJourney?.metrics.distanceMiles ?? locationService.distanceMiles
            )
        }
        .photosPicker(
            isPresented: $showMediaPicker,
            selection: $pickedMedia,
            selectionBehavior: .ordered,
            matching: .any(of: [.images, .videos]),
            preferredItemEncoding: .current
        )
        .onChange(of: pickedMedia) { _, items in
            guard !items.isEmpty else { return }
            if let mediaPickerTripID { attachments.add(items, to: mediaPickerTripID) }
            pickedMedia = []
        }
        .alert(
            "Couldn't Add",
            isPresented: Binding(
                get: { attachments.importProblem != nil },
                set: { if !$0 { attachments.clearImportProblem() } }
            ),
            presenting: attachments.importProblem
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { problem in
            Text(problem)
        }
        .sensoryFeedback(.success, trigger: finishedJourney?.uploadState) { _, state in
            state == .saved
        }
        .sensoryFeedback(.error, trigger: finishedJourney?.uploadState) { _, state in
            state == .failed
        }
    }

    private func scrims(in size: CGSize, safeArea: EdgeInsets) -> some View {
        let fullHeight = size.height + safeArea.top + safeArea.bottom

        return ZStack {
            LinearGradient(
                colors: [.black.opacity(0.6), .black.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: safeArea.top + 76)
            .frame(maxHeight: .infinity, alignment: .top)

            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.55), location: 0.3),
                    .init(color: .black.opacity(0.85), location: 0.62),
                    .init(color: .black, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: min(panelHeight + safeArea.bottom + 96, fullHeight))
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private var topOverlay: some View {
        HStack(alignment: .top) {
            Spacer()

            mapControls
        }
        .padding(.horizontal, 20)
        .padding(.top, topInset)
    }

    private var mapControls: some View {
        GlassEffectContainer(spacing: mapControlSpacing) {
            VStack(spacing: mapControlSpacing) {
                Button {
                    withAnimation { isLocked = true }
                } label: {
                    mapControlIcon("lock.fill")
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Lock Screen")

                VStack(spacing: 0) {
                    Button {
                        showFullscreenMap = true
                    } label: {
                        mapControlIcon("arrow.up.left.and.arrow.down.right")
                    }
                    .accessibilityLabel("Full-Screen Map")

                    Button {
                        withAnimation(.smooth(duration: 0.25)) {
                            liveMapCameraMode = .followUser
                        }
                    } label: {
                        mapControlIcon(
                            liveMapCameraMode == .followUser ? "location.fill" : "location",
                            tint: liveMapCameraMode == .followUser ? AppConstants.journeyGreen : .white
                        )
                        .contentTransition(.symbolEffect(.replace))
                    }
                    .accessibilityLabel("Follow My Location")
                    .accessibilityValue(liveMapCameraMode == .followUser ? "On" : "Off")
                }
                .glassEffect(.regular.interactive(), in: .capsule)

                if let tripID = locationService.activeTripID {
                    addMediaButton(tripID: tripID)
                }
            }
        }
        // Outside the container, which draws its glass over anything overlaid on a button in it.
        .overlay(alignment: .bottomTrailing) {
            if let tripID = locationService.activeTripID {
                mediaCountBadge(attachments.count(for: tripID))
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func mediaCountBadge(_ count: Int) -> some View {
        if count > 0 {
            Text("\(count)")
                .font(.montserrat(size: 11, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.black)
                .padding(.horizontal, 5)
                .frame(minWidth: 18, minHeight: 18)
                .background(AppConstants.journeyGreen, in: .capsule)
                .offset(x: 4, y: 14 - mapControlSize)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func addMediaButton(tripID: String) -> some View {
        let count = attachments.count(for: tripID)
        return Button {
            mediaPickerTripID = tripID
            showMediaPicker = true
        } label: {
            mapControlIcon("photo.badge.plus")
        }
        .glassEffect(.regular.interactive(), in: .circle)
        .contextMenu {
            if count > 0 {
                Button("Remove All Added", systemImage: "trash", role: .destructive) {
                    attachments.removeAll(from: tripID)
                }
            }
        }
        .sensoryFeedback(.success, trigger: count) { old, new in new > old }
        .accessibilityLabel("Add Photos and Videos")
        .accessibilityValue(attachments.label(for: tripID).map { "\($0) added" } ?? "")
    }

    private func mapControlIcon(_ systemName: String, tint: Color = .white) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: mapControlSize, height: mapControlSize)
            .contentShape(.rect)
    }

    private var bottomPanel: some View {
        ZStack(alignment: .bottomTrailing) {
            RecordingCaption(
                phase: phase,
                metrics: finishedJourney?.metrics ?? liveMetrics,
                place: finishedJourney?.place ?? roadLabel,
                hasLocation: locationService.latestLocation != nil,
                isWaitingForGPS: locationService.isRecording && locationService.routeCoordinates.isEmpty,
                uploadState: finishedJourney?.uploadState,
                mediaNote: mediaNote,
                trailingInset: phase == .recording ? controlHeight + 12 : 0,
                hidesBottomRows: isConfirmingStop
            )
            .allowsHitTesting(false)
            .padding(.bottom, phase == .recording ? 0 : controlHeight + 16)

            actionButtons
        }
        .frame(maxWidth: verticalSizeClass == .compact ? 400 : 560)
        .padding(.horizontal, 20)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            panelHeight = height
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            if isStopCircle {
                Spacer(minLength: 0)
            }

            primaryButton

            if isConfirmingStop || (phase == .finished && finishedJourney?.uploadState != .notSaved) {
                Button(isConfirmingStop ? "Keep Recording" : "Done", systemImage: "xmark") {
                    if isConfirmingStop {
                        stopConfirmationStartedAt = nil
                    } else {
                        dismissFinishedJourney()
                    }
                }
                .labelStyle(.iconOnly)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: controlHeight, height: controlHeight)
                .contentShape(.circle)
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .transition(.opacity.combined(with: .scale(scale: 0.6)))
            }
        }
    }

    private var isStopCircle: Bool {
        phase == .recording && !isConfirmingStop
    }

    private var primaryButton: some View {
        Button(action: handlePrimaryTap) {
            primaryLabel
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(width: isStopCircle ? controlHeight : nil, height: controlHeight)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .disabled(finishedJourney?.uploadState == .saving)
        .glassEffect(.regular.tint(primaryTint).interactive(), in: .capsule)
    }

    private var primaryTint: Color {
        switch phase {
        case .idle: AppConstants.journeyGreen
        case .recording: AppConstants.redAction
        case .finished:
            finishedJourney?.uploadState == .saved ? AppConstants.journeyGreen : .white.opacity(0.14)
        }
    }

    @ViewBuilder
    private var primaryLabel: some View {
        switch phase {
        case .idle:
            actionLabel("Start Journey", systemImage: "play.fill", color: .black)
        case .recording:
            if isConfirmingStop {
                actionLabel("Stop Recording", systemImage: "stop.fill", color: .white)
                    .accessibilityLabel("Confirm Stop Recording")
            } else {
                Image(systemName: "stop.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.white)
                    .accessibilityLabel("Stop Recording")
                    .transition(.opacity.animation(.easeOut(duration: 0.12)))
            }
        case .finished:
            switch finishedJourney?.uploadState ?? .saving {
            case .saving:
                HStack(spacing: 10) {
                    ProgressView()
                        .tint(.white)
                    Text("Saving...")
                        .font(.montserrat(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                }
                .transition(.opacity.animation(.easeOut(duration: 0.12)))
            case .saved:
                actionLabel("View Journey", systemImage: "arrow.up.forward", color: .black)
            case .notSaved:
                actionLabel("Done", systemImage: "checkmark", color: .white)
            case .failed:
                actionLabel("View Uploads", systemImage: "arrow.up.circle", color: .white)
            }
        }
    }

    private func actionLabel(_ title: String, systemImage: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .bold))
            Text(title)
                .font(.montserrat(size: 17, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .foregroundStyle(color)
        .transition(.opacity.animation(.easeOut(duration: 0.12)))
    }

    private func handlePrimaryTap() {
        switch phase {
        case .idle, .recording:
            handleStartStopTap()
        case .finished:
            switch finishedJourney?.uploadState ?? .saving {
            case .saving:
                break
            case .saved:
                if let startedAt = finishedJourney?.startedAt {
                    onViewJourney(startedAt)
                }
                dismissFinishedJourney()
            case .notSaved:
                dismissFinishedJourney()
            case .failed:
                onViewUploads()
                dismissFinishedJourney()
            }
        }
    }

    private func handleStartStopTap() {
        if locationService.isRecording {
            guard confirmBeforeStopping else {
                stopRecording()
                return
            }
            if let startedAt = stopConfirmationStartedAt {
                if Date().timeIntervalSince(startedAt) >= stopConfirmationTapDelay {
                    stopRecording()
                }
            } else {
                stopConfirmationStartedAt = Date()
                AccessibilityNotification.Announcement("Tap again to stop recording").post()
            }
        } else {
            locationService.startRecording()
        }
    }

    private func stopRecording() {
        stopConfirmationStartedAt = nil
        if journeyFinisher.stop() != nil {
            liveMapCameraMode = .overview
        }
    }

    private func dismissFinishedJourney() {
        journeyFinisher.dismiss()
        liveMapCameraMode = .followUser
    }
}

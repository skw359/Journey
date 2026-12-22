// Starts a journey for Siri, Shortcuts and the Start widget. Shared so the widget can name it.

import AppIntents

struct StartJourneyIntent: AppIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Journey"
    static let description = IntentDescription(
        "Starts recording a new journey, the same as tapping Start Journey in the app.",
        categoryName: "Recording"
    )

    /// Runs without opening the app when location is Always. With While Using, or permission not
    /// yet asked, iOS won't start location updates from the background, so the app opens first.
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

#if WIDGET_EXTENSION
    // Never runs here: the system performs a LiveActivityIntent in the app's process.
    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "")
    }
#else
    @Dependency private var locationService: LocationService

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        var readiness = currentReadiness()
        if readiness == .needsForeground {
            try await continueInForeground("Journey needs to open to start recording.", alwaysConfirm: false)
            readiness = currentReadiness()
        }

        switch readiness {
        case .alreadyRecording:
            return .result(dialog: "A journey is already recording.")
        case .notPaired:
            throw StartJourneyError.notPaired
        case .locationDenied:
            throw StartJourneyError.locationDenied
        case .needsForeground:
            throw StartJourneyError.couldNotOpen
        case .ready:
            break
        }

        locationService.startRecording()
        guard locationService.isRecording else { throw StartJourneyError.didNotStart }

        // A trip started from the background gets the same keep-alive steps as one that was
        // started in the app and then left.
        if systemContext.currentMode == .background {
            locationService.appDidEnterBackground()
        }

        return .result(dialog: "Journey started. Recording your route.")
    }

    private func currentReadiness() -> StartJourneyReadiness {
        StartJourneyReadiness(
            isPaired: ServerPairing.stored != nil,
            isRecording: locationService.isRecording,
            locationAuthorization: locationService.locationAuthorization,
            isInForeground: systemContext.currentMode == .foreground
        )
    }
#endif
}

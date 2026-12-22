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
        let started = try await startJourney(with: locationService)
        return .result(dialog: started ? "Journey started. Recording your route." : "A journey is already recording.")
    }
#endif
}

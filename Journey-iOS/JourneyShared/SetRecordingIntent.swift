// What the Control Center, Lock Screen and Action button control does.

import AppIntents

struct SetRecordingIntent: SetValueIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Record Journey"
    /// Shortcuts already has Start Journey and Stop Journey.
    static let isDiscoverable = false
    static let supportedModes: IntentModes = StartJourneyIntent.supportedModes

    @Parameter(title: "Recording")
    var value: Bool

#if WIDGET_EXTENSION
    // Never runs here: the system performs a LiveActivityIntent in the app's process.
    func perform() async throws -> some IntentResult { .result() }
#else
    @Dependency private var locationService: LocationService
    @Dependency private var journeyFinisher: JourneyFinisher

    @MainActor
    func perform() async throws -> some IntentResult {
        // A start or stop that failed must not leave the control showing the wrong state.
        defer { JourneyWidgets.reloadControl() }
        if value {
            try await startJourney(with: locationService)
        } else if locationService.isRecording, journeyFinisher.stop() == nil {
            throw StopJourneyError.couldNotPackage
        }
        return .result()
    }
#endif
}

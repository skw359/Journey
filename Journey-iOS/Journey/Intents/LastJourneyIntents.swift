// Siri and Shortcuts actions about the last saved journey: hear a summary of it, or open it.
// "Last" means the most recently finished journey on the server (JourneyCatalog.latest), so a
// trip that's still recording or still uploading isn't it.

import AppIntents
import Foundation

struct GetLastJourneyIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Last Journey"
    static let description = IntentDescription(
        "Says where and when your last journey was, how far it went and how long it took, and passes it on to the next action.",
        categoryName: "Journeys"
    )

    static let supportedModes: IntentModes = .background
    /// Journey history is private, so a locked iPhone asks to be unlocked first.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var uploadManager: UploadManager

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<JourneyEntity> & ProvidesDialog {
        let latest: JourneySummary
        do {
            latest = try await JourneyCatalog.shared.latest(maxAge: JourneyCatalog.readFreshness)
        } catch {
            throw JourneyIntentError(error)
        }
        let summary = JourneySpeech.summary(of: latest, as: .last, useMetric: JourneyPreferences.useMetric)
        let spoken = uploadManager.hasPendingTrips ? "\(JourneyPreferences.pendingUploadNote) \(summary)" : summary
        return .result(value: JourneyEntity(summary: latest), dialog: "\(spoken)")
    }
}

struct ShowLastJourneyIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Last Journey"
    static let description = IntentDescription(
        "Opens your last journey in Journey.",
        categoryName: "Journeys"
    )

    /// Finds the journey first, so the app only opens when there's something to show.
    static let supportedModes: IntentModes = .foreground(.dynamic)

    @Dependency private var navigator: JourneyNavigator

    @MainActor
    func perform() async throws -> some IntentResult {
        let latest: JourneySummary
        do {
            latest = try await JourneyCatalog.shared.latest(maxAge: JourneyCatalog.readFreshness)
        } catch {
            throw JourneyIntentError(error)
        }
        if systemContext.currentMode != .foreground {
            try await continueInForeground(nil, alwaysConfirm: false)
        }
        navigator.open(journeyID: latest.id)
        return .result()
    }
}

struct OpenJourneyIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Journey"
    static let description = IntentDescription(
        "Opens a saved journey in Journey.",
        categoryName: "Journeys"
    )

    @Parameter(title: "Journey", requestValueDialog: "Which journey?")
    var target: JourneyEntity

    @Dependency private var navigator: JourneyNavigator

    @MainActor
    func perform() async throws -> some IntentResult {
        do {
            guard try await JourneyCatalog.shared.journey(id: target.id) != nil else {
                throw JourneyIntentError.journeyNotFound
            }
        } catch {
            throw JourneyIntentError(error)
        }
        navigator.open(journeyID: target.id)
        return .result()
    }
}

enum JourneyPreferences {
    static var useMetric: Bool { UserDefaults.standard.bool(forKey: AppConstants.useMetricUnitsKey) }

    static let pendingUploadNote = "Your newest trip is still uploading, so this is the last one on your server."
}

extension UploadManager {
    /// Trips recorded on this phone or the watch that haven't reached the server yet.
    var hasPendingTrips: Bool {
        queue.contains { $0.status != .complete }
    }
}

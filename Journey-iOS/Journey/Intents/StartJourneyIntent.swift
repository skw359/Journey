// Siri and Shortcuts action that starts recording a journey, the same way the Start Journey
// button does.

import AppIntents
import CoreLocation

struct StartJourneyIntent: AppIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Start Journey"
    static let description = IntentDescription(
        "Starts recording a new journey, the same as tapping Start Journey in the app.",
        categoryName: "Recording"
    )

    /// Runs without opening the app when it can. Opening it is needed only when the app has
    /// While Using location access, because iOS doesn't let a background app start location
    /// updates under that permission.
    static let supportedModes: IntentModes = [.background, .foreground(.dynamic)]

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
}

/// Whether a journey can start right now, and if not, why.
enum StartJourneyReadiness: Equatable {
    case ready
    case alreadyRecording
    case notPaired
    case locationDenied
    case needsForeground

    init(
        isPaired: Bool,
        isRecording: Bool,
        locationAuthorization: CLAuthorizationStatus,
        isInForeground: Bool
    ) {
        if isRecording {
            self = .alreadyRecording
        } else if !isPaired {
            // The Start Journey button only exists once the app is paired.
            self = .notPaired
        } else {
            switch locationAuthorization {
            case .denied, .restricted:
                self = .locationDenied
            case .authorizedAlways:
                self = .ready
            default:
                // While Using, or not asked yet: the app must be open to record or to ask.
                self = isInForeground ? .ready : .needsForeground
            }
        }
    }
}

enum StartJourneyError: Error, CustomLocalizedStringResourceConvertible {
    case notPaired
    case locationDenied
    case couldNotOpen
    case didNotStart

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notPaired:
            "Journey isn't connected to your server yet. Open Journey and pair it first."
        case .locationDenied:
            "Journey can't record without location access. Turn on Location for Journey in Settings."
        case .couldNotOpen:
            "Journey needs to be open to start recording. Open Journey and tap Start Journey."
        case .didNotStart:
            "Journey couldn't start recording. Open Journey and try again."
        }
    }
}

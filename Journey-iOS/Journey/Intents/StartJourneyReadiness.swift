// Starting a journey for Siri, Shortcuts, the widget and the control: whether it can, and the
// errors when not.

import AppIntents
import CoreLocation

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

extension AppIntent {
    /// Starts recording, opening the app first if it has to. Returns false if a journey was
    /// already recording.
    @MainActor
    @discardableResult
    func startJourney(with locationService: LocationService) async throws -> Bool {
        var readiness = currentReadiness(locationService)
        if readiness == .needsForeground {
            try await continueInForeground("Journey needs to open to start recording.", alwaysConfirm: false)
            readiness = currentReadiness(locationService)
        }

        switch readiness {
        case .alreadyRecording:
            return false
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
        return true
    }

    @MainActor
    private func currentReadiness(_ locationService: LocationService) -> StartJourneyReadiness {
        StartJourneyReadiness(
            isPaired: ServerPairing.stored != nil,
            isRecording: locationService.isRecording,
            locationAuthorization: locationService.locationAuthorization,
            isInForeground: systemContext.currentMode == .foreground
        )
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

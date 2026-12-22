// Whether Siri, Shortcuts or the widget can start a journey, and the errors when not.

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

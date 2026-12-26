// Why a Siri or Shortcuts action about saved journeys couldn't finish, in words Siri can say.

import AppIntents
import Foundation

enum JourneyIntentError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    case notPaired
    case pairingRejected
    case offline
    case serverUnavailable
    case journeyNotFound
    case noJourneys
    case nameEmpty
    case nameTooLong
    case invalidDateRange
    case failed

    init(_ error: Error) {
        switch error {
        case let error as JourneyIntentError:
            self = error
        case let error as JourneyName.Problem:
            self = error == .empty ? .nameEmpty : .nameTooLong
        case APIError.notPaired:
            self = .notPaired
        case APIError.httpError(let status):
            switch status {
            case 401, 403: self = .pairingRejected
            case 404: self = .journeyNotFound
            default: self = .serverUnavailable
            }
        case APIError.serverError(let status, _):
            self = status == 404 ? .journeyNotFound : .serverUnavailable
        case APIError.serverOutdated, APIError.editedSinceCombine:
            self = .failed
        case APIError.networkError, is URLError:
            self = .offline
        default:
            self = .failed
        }
    }

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notPaired:
            "Journey isn't connected to your server yet. Open Journey and pair it first."
        case .pairingRejected:
            "Your Journey server didn't accept this iPhone. Open Journey and pair it again in Settings."
        case .offline:
            "Couldn't reach your Journey server. Check your connection and try again."
        case .serverUnavailable:
            "Your Journey server couldn't answer right now. Try again in a moment."
        case .journeyNotFound:
            "That journey isn't on your server anymore."
        case .noJourneys:
            "You don't have any saved journeys yet."
        case .nameEmpty:
            "A journey's name can't be empty."
        case .nameTooLong:
            "Journey names are limited to 200 characters."
        case .invalidDateRange:
            "The end date is before the start date."
        case .failed:
            "Journey couldn't do that. Try again in the app."
        }
    }

    var spoken: String { String(localized: localizedStringResource) }
}

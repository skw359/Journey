// Requests from Siri, Shortcuts or Spotlight to show a saved journey. ContentView switches to the
// Journeys tab and JourneysScreen opens it.

import Foundation

@Observable
final class JourneyNavigator {
    struct Request: Equatable {
        let id = UUID()
        let journeyID: String
    }

    private(set) var pending: Request?

    func open(journeyID: String) {
        pending = Request(journeyID: journeyID)
    }

    /// Hands the request over once, so it isn't opened twice.
    func take() -> String? {
        defer { pending = nil }
        return pending?.journeyID
    }
}

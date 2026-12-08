// Requests to show one saved journey, from Siri, Shortcuts or a Spotlight result. ContentView
// switches to the Journeys tab and JourneysScreen opens the journey, whether the app was just
// launched for it or already running.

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

// The messages the watch sends the iPhone to ask about saved journeys, and the iPhone's replies.
// The watch can't reach the server, so the iPhone answers from it and does the talking: the
// watch only speaks what comes back, and only reports success when the iPhone says so.

import Foundation

struct WatchJourneyRequest: Equatable, Sendable {
    nonisolated static let messageType = "journeyRequest"

    enum Action: Equatable, Sendable {
        /// The last saved journey, read fresh from the server.
        case lastJourney
        case rename(journeyID: String, name: String)
        case setTravelMode(journeyID: String, mode: JourneyTravelMode)
        case statistics(JourneyPeriod)
    }

    let action: Action

    nonisolated init(_ action: Action) {
        self.action = action
    }

    nonisolated init?(message: [String: Any]) {
        guard message["type"] as? String == Self.messageType else { return nil }
        let journeyID = message["journeyID"] as? String
        switch message["action"] as? String {
        case "lastJourney":
            action = .lastJourney
        case "rename":
            guard let journeyID, let name = message["name"] as? String else { return nil }
            action = .rename(journeyID: journeyID, name: name)
        case "setTravelMode":
            guard let journeyID,
                  let raw = message["mode"] as? String,
                  let mode = JourneyTravelMode(rawValue: raw) else { return nil }
            action = .setTravelMode(journeyID: journeyID, mode: mode)
        case "statistics":
            guard let raw = message["period"] as? String, let period = JourneyPeriod(rawValue: raw) else { return nil }
            action = .statistics(period)
        default:
            return nil
        }
    }

    nonisolated var message: [String: Any] {
        var message: [String: Any] = ["type": Self.messageType]
        switch action {
        case .lastJourney:
            message["action"] = "lastJourney"
        case .rename(let journeyID, let name):
            message["action"] = "rename"
            message["journeyID"] = journeyID
            message["name"] = name
        case .setTravelMode(let journeyID, let mode):
            message["action"] = "setTravelMode"
            message["journeyID"] = journeyID
            message["mode"] = mode.rawValue
        case .statistics(let period):
            message["action"] = "statistics"
            message["period"] = period.rawValue
        }
        return message
    }
}

struct WatchJourneyReply: Equatable, Sendable {
    /// What Siri says: the answer, or why it couldn't be done.
    let spoken: String
    let succeeded: Bool
    /// The journey the answer is about, so a follow-up change targets that same one.
    let journeyID: String?
    let journeyName: String?

    static func success(_ spoken: String, journeyID: String? = nil, journeyName: String? = nil) -> Self {
        Self(spoken: spoken, succeeded: true, journeyID: journeyID, journeyName: journeyName)
    }

    static func failure(_ spoken: String) -> Self {
        Self(spoken: spoken, succeeded: false, journeyID: nil, journeyName: nil)
    }

    nonisolated init(spoken: String, succeeded: Bool, journeyID: String?, journeyName: String?) {
        self.spoken = spoken
        self.succeeded = succeeded
        self.journeyID = journeyID
        self.journeyName = journeyName
    }

    nonisolated init?(message: [String: Any]) {
        guard let spoken = message["spoken"] as? String, let succeeded = message["ok"] as? Bool else { return nil }
        self.init(
            spoken: spoken,
            succeeded: succeeded,
            journeyID: message["journeyID"] as? String,
            journeyName: message["journeyName"] as? String
        )
    }

    nonisolated var message: [String: Any] {
        var message: [String: Any] = ["spoken": spoken, "ok": succeeded]
        if let journeyID { message["journeyID"] = journeyID }
        if let journeyName { message["journeyName"] = journeyName }
        return message
    }
}

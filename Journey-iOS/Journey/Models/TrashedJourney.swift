// A journey in Recently Deleted, as the server lists it.

import Foundation

struct TrashedJourney: Decodable, Identifiable, Hashable {
    /// The Recently Deleted entry's ID, not the journey's.
    let id: String
    let name: String?
    let distance: String?
    let duration: String?
    let origin: String?
    let travelMode: String?
    let startTime: String?
    let deletedAt: String?
    let expiresAt: String?

    var displayName: String { name ?? "Journey" }

    var distanceMiles: Double { distance.flatMap(Double.init) ?? 0 }

    var startDate: Date? { startTime.flatMap { ISODateParser.date(from: $0) } }

    /// Why it's here. The server also puts recordings it didn't keep in Recently Deleted.
    var reason: String {
        switch origin {
        case "rejected_short": "Too short to keep"
        case "rejected_insufficient": "Not enough data"
        default: "Deleted"
        }
    }

    func timeLeft(now: Date = .now) -> String? {
        guard let expiry = expiresAt.flatMap({ ISODateParser.date(from: $0) }) else { return nil }
        let seconds = expiry.timeIntervalSince(now)
        guard seconds > 0 else { return "Deletes soon" }
        let days = Int((seconds / 86_400).rounded(.up))
        return days == 1 ? "1 day left" : "\(days) days left"
    }
}

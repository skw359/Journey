import Foundation

struct JourneyShare: Decodable, Identifiable {
    let id: String
    let url: URL
    let hideMeters: Int
    let includePhotos: Bool
    let expiresAt: String?

    var summary: String {
        var parts: [String] = []
        if let expiresAt, let date = ISODateParser.date(from: expiresAt) {
            parts.append("Expires \(date.formatted(date: .abbreviated, time: .omitted))")
        } else {
            parts.append("No expiry")
        }
        parts.append(hideMeters > 0 ? "start and end hidden" : "full route")
        parts.append(includePhotos ? "with photos" : "no photos")
        return parts.joined(separator: " · ")
    }
}

struct JourneyShareOptions: Encodable {
    let routeId: String
    let expiresInDays: Int?
    let hideMeters: Int
    let includePhotos: Bool

    private enum CodingKeys: String, CodingKey {
        case routeId, expiresInDays, hideMeters, includePhotos
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(routeId, forKey: .routeId)
        // An explicit null means no expiry; leaving it out gets the server's 7 days.
        try container.encode(expiresInDays, forKey: .expiresInDays)
        try container.encode(hideMeters, forKey: .hideMeters)
        try container.encode(includePhotos, forKey: .includePhotos)
    }
}

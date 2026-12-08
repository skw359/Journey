// The paired account's saved journeys, as the Journeys tab, Siri, Shortcuts, Spotlight and the
// watch see them. One place fetches the list, picks the last journey and makes changes, so every
// surface agrees on which journey is meant.

import AppIntents
import CryptoKit
import Foundation

@Observable
final class JourneyCatalog {
    static let shared = JourneyCatalog()

    /// How old a cached list may be for answering a question. Changes always read a fresh list.
    nonisolated static let readFreshness: TimeInterval = 60

    /// Goes up whenever a journey changes from outside the open screens (Siri, Shortcuts, the
    /// watch), so they can reload.
    private(set) var revision = 0

    /// The server calls, replaceable in tests.
    struct API {
        var fetchJourneys: () async throws -> [JourneySummary]
        var rename: (_ id: String, _ name: String) async throws -> Void
        var setTravelMode: (_ id: String, _ mode: String) async throws -> Void

        static let live = API(
            fetchJourneys: { try await APIService.shared.fetchJourneys() },
            rename: { try await APIService.shared.renameJourney(id: $0, newName: $1) },
            setTravelMode: { try await APIService.shared.setTravelMode(id: $0, mode: $1) }
        )
    }

    @ObservationIgnored private let api: API
    @ObservationIgnored private let currentAccount: () -> String?
    @ObservationIgnored private let onFetch: ([JourneySummary], String) -> Void
    @ObservationIgnored private var cache: (account: String, fetchedAt: Date, journeys: [JourneySummary])?

    init(
        api: API = .live,
        currentAccount: @escaping () -> String? = { JourneyAccount.current },
        onFetch: @escaping ([JourneySummary], String) -> Void = { journeys, account in
            JourneySpotlight.shared.reconcile(journeys, account: account)
            JourneyShortcuts.updateAppShortcutParameters()
        }
    ) {
        self.api = api
        self.currentAccount = currentAccount
        self.onFetch = onFetch
    }

    /// Every saved journey, newest first as the server sends them. Journeys in Trash and trips
    /// still on this phone waiting to upload aren't in it.
    func journeys(maxAge: TimeInterval = readFreshness) async throws -> [JourneySummary] {
        guard let account = currentAccount() else { throw APIError.notPaired }
        if let cache, cache.account == account, Date.now.timeIntervalSince(cache.fetchedAt) <= maxAge {
            return cache.journeys
        }
        let fetched = try await api.fetchJourneys()
        // A list fetched for an account that was replaced meanwhile must not be kept or shown.
        guard currentAccount() == account else { throw APIError.notPaired }
        cache = (account, .now, fetched)
        onFetch(fetched, account)
        return fetched
    }

    /// The journey with this ID, or nil if it's gone (deleted, or from another account).
    func journey(id: String, maxAge: TimeInterval = readFreshness) async throws -> JourneySummary? {
        if let found = try await journeys(maxAge: maxAge).first(where: { $0.id == id }) { return found }
        guard maxAge > 0 else { return nil }
        // A cached list may predate the journey.
        return try await journeys(maxAge: 0).first { $0.id == id }
    }

    /// The most recently finished saved journey. A fresh list by default, because a change aimed
    /// at "my last journey" must not land on an older one.
    func latest(maxAge: TimeInterval = 0) async throws -> JourneySummary {
        guard let latest = Self.latestCompleted(in: try await journeys(maxAge: maxAge)) else {
            throw JourneyIntentError.noJourneys
        }
        return latest
    }

    /// Latest by end time, then start time, then ID, so ties always pick the same journey.
    static func latestCompleted(in journeys: [JourneySummary]) -> JourneySummary? {
        journeys.max { isOrderedBefore($0, $1) }
    }

    static func isOrderedBefore(_ a: JourneySummary, _ b: JourneySummary) -> Bool {
        let aDate = a.completionDate ?? .distantPast
        let bDate = b.completionDate ?? .distantPast
        if aDate != bDate { return aDate < bDate }
        let aStart = a.startDate ?? .distantPast
        let bStart = b.startDate ?? .distantPast
        if aStart != bStart { return aStart < bStart }
        return a.id < b.id
    }

    /// Renames with the same rules as the server, and returns the name that was saved. A screen
    /// that reloads by itself passes `announce: false`, so the change doesn't reload it twice.
    @discardableResult
    func rename(_ id: String, to rawName: String, announce: Bool = true) async throws -> String {
        let name = try JourneyName.validated(rawName)
        try await api.rename(id, name)
        didChange(id, announce: announce) { $0.with(name: name) }
        return name
    }

    func setTravelMode(_ id: String, to mode: JourneyTravelMode) async throws {
        try await api.setTravelMode(id, mode.rawValue)
        didChange(id, announce: true) { $0.with(travelMode: mode.rawValue) }
    }

    /// Forgets everything, for when the pairing changes.
    func reset() {
        cache = nil
        revision += 1
    }

    /// Updates the cached list in place, so Spotlight and the next answer reflect the change
    /// without another download.
    private func didChange(_ id: String, announce: Bool, _ update: (JourneySummary) -> JourneySummary) {
        if let cache, cache.account == currentAccount() {
            let journeys = cache.journeys.map { $0.id == id ? update($0) : $0 }
            self.cache = (cache.account, cache.fetchedAt, journeys)
            onFetch(journeys, cache.account)
        }
        if announce { revision += 1 }
    }
}

/// Which paired account the phone is using: a hash of the server address and token, so caches
/// and Spotlight entries from one pairing are never taken for another's. Re-pairing, even to the
/// same account, gives a new value; everything is rebuilt then anyway.
enum JourneyAccount {
    static var current: String? {
        guard let pairing = ServerPairing.stored else { return nil }
        return identifier(baseURL: pairing.baseURL, token: pairing.bearerToken)
    }

    nonisolated static func identifier(baseURL: String, token: String) -> String {
        let digest = SHA256.hash(data: Data("\(baseURL)\n\(token)".utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }
}

/// The server's rules for journey names (PATCH /api/routes/:id/name).
enum JourneyName {
    nonisolated static let maxLength = 200

    enum Problem: Error, Equatable {
        case empty
        case tooLong
    }

    nonisolated static func validated(_ raw: String) throws(Problem) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw .empty }
        // The server counts JavaScript string length, which is UTF-16 code units.
        guard trimmed.utf16.count <= maxLength else { throw .tooLong }
        return trimmed
    }
}

extension JourneySummary {
    /// When the journey finished; its start if the end is missing.
    var completionDate: Date? { endDate ?? startDate }

    var mode: JourneyTravelMode? { travelMode.flatMap(JourneyTravelMode.init(rawValue:)) }

    /// The cities the route passed, in order, with empty names dropped.
    var cities: [String] { (citiesPassed ?? []).filter { !$0.isEmpty } }

    var origin: String? { cities.first }

    var destination: String? { cities.last }

    var distanceMiles: Double? { distance.flatMap(Double.init) }

    /// From the server's "1h 23m", or from the start and end times if that's missing.
    var durationSeconds: Int? {
        if let duration { return DurationFormatter.parseCompact(duration) }
        guard let startDate, let endDate, endDate >= startDate else { return nil }
        return Int(endDate.timeIntervalSince(startDate))
    }

    func with(name: String? = nil, travelMode: String? = nil) -> JourneySummary {
        JourneySummary(
            id: id,
            name: name ?? self.name,
            date: date,
            startTime: startTime,
            endTime: endTime,
            distance: distance,
            duration: duration,
            watchRecorded: watchRecorded,
            waypointCount: waypointCount,
            photoCount: photoCount,
            coverPhoto: coverPhoto,
            travelMode: travelMode ?? self.travelMode,
            avgSpeed: avgSpeed,
            citiesPassed: citiesPassed,
            placesPassed: placesPassed
        )
    }
}

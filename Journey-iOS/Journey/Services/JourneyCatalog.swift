// The paired account's saved journeys. The Journeys tab, Siri, Shortcuts, Spotlight and the watch
// all read and change them here, so they agree on which journey is meant.

import AppIntents
import CryptoKit
import Foundation
import WidgetKit

@Observable
final class JourneyCatalog {
    static let shared = JourneyCatalog()

    /// How old a cached list may be for reads. Changes always fetch first.
    nonisolated static let readFreshness: TimeInterval = 60

    /// Goes up when a journey changes away from the Journeys tab, so open screens reload.
    private(set) var revision = 0

    /// The server calls, replaceable in tests.
    struct API {
        var fetchJourneys: () async throws -> [JourneySummary]
        var rename: (_ id: String, _ name: String) async throws -> Void
        var setTravelMode: (_ id: String, _ mode: String) async throws -> Void
        var delete: (_ id: String) async throws -> Void
        var restore: (_ trashID: String) async throws -> Void
        var combine: (_ ids: [String], _ name: String) async throws -> String
        var undoCombine: (_ id: String, _ force: Bool) async throws -> Void

        static let live = API(
            fetchJourneys: { try await APIService.shared.fetchJourneys() },
            rename: { try await APIService.shared.renameJourney(id: $0, newName: $1) },
            setTravelMode: { try await APIService.shared.setTravelMode(id: $0, mode: $1) },
            delete: { try await APIService.shared.deleteJourney(id: $0) },
            restore: { try await APIService.shared.restoreTrashedJourney(id: $0) },
            combine: { try await APIService.shared.combineJourneys(ids: $0, name: $1) },
            undoCombine: { try await APIService.shared.undoCombine(id: $0, force: $1) }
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
            JourneyWidgets.update(journeys)
        }
    ) {
        self.api = api
        self.currentAccount = currentAccount
        self.onFetch = onFetch
    }

    /// Every saved journey (the server doesn't page). Trashed journeys and trips still waiting to
    /// upload aren't in it.
    func journeys(maxAge: TimeInterval = readFreshness) async throws -> [JourneySummary] {
        guard let account = currentAccount() else { throw APIError.notPaired }
        if let cache, cache.account == account, Date.now.timeIntervalSince(cache.fetchedAt) <= maxAge {
            return cache.journeys
        }
        let fetched = try await api.fetchJourneys()
        // The pairing changed while this was in flight.
        guard currentAccount() == account else { throw APIError.notPaired }
        cache = (account, .now, fetched)
        onFetch(fetched, account)
        return fetched
    }

    /// The journey with this ID, or nil if it's gone (deleted, or from another account).
    func journey(id: String, maxAge: TimeInterval = readFreshness) async throws -> JourneySummary? {
        if let found = try await journeys(maxAge: maxAge).first(where: { $0.id == id }) { return found }
        guard maxAge > 0 else { return nil }
        return try await journeys(maxAge: 0).first { $0.id == id }
    }

    /// The most recently finished saved journey, from a fresh list by default so a change aimed at
    /// "my last journey" can't land on an older one.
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

    /// Returns the trimmed name that was saved. A screen that reloads by itself passes
    /// `announce: false`.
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

    /// Moves a journey to Recently Deleted. One that's already gone counts as deleted.
    /// The screen that calls this, `combine` or `undoCombine` reloads by itself.
    func delete(_ id: String) async throws {
        do {
            try await api.delete(id)
        } catch APIError.serverError(404, _), APIError.httpError(404) {
        }
        guard let cache, cache.account == currentAccount() else { return }
        let journeys = cache.journeys.filter { $0.id != id }
        self.cache = (cache.account, cache.fetchedAt, journeys)
        onFetch(journeys, cache.account)
    }

    /// Takes a Recently Deleted entry's ID, not the journey's.
    func restore(trashID: String) async throws {
        defer { forgetList(announce: true) }
        try await api.restore(trashID)
    }

    /// Returns the combined journey's ID.
    func combine(_ ids: [String], name rawName: String) async throws -> String {
        let name = try JourneyName.validated(rawName)
        // Even after an error: the server may have finished after the request timed out.
        defer { forgetList(announce: false) }
        return try await api.combine(ids, name)
    }

    func undoCombine(_ id: String, force: Bool) async throws {
        defer { forgetList(announce: false) }
        try await api.undoCombine(id, force)
    }

    private func forgetList(announce: Bool) {
        cache = nil
        if announce { revision += 1 }
    }

    /// For when the pairing changes.
    func reset() {
        cache = nil
        revision += 1
    }

    /// Updates the cached list in place instead of downloading it again.
    private func didChange(_ id: String, announce: Bool, _ update: (JourneySummary) -> JourneySummary) {
        if let cache, cache.account == currentAccount() {
            let journeys = cache.journeys.map { $0.id == id ? update($0) : $0 }
            self.cache = (cache.account, cache.fetchedAt, journeys)
            onFetch(journeys, cache.account)
        }
        if announce { revision += 1 }
    }
}

/// Keeps the widgets' copy of the journey list current.
enum JourneyWidgets {
    static func update(_ journeys: [JourneySummary]) {
        let entries = journeys.compactMap { journey in
            journey.startDate.map {
                JourneySnapshot.Entry(id: journey.id, name: journey.displayName, start: $0,
                                      miles: journey.distanceMiles ?? 0, end: journey.endDate,
                                      seconds: journey.durationSeconds, place: journey.destination,
                                      photo: journey.coverPhoto)
            }
        }
        let snapshot = JourneySnapshot(useMetric: useMetric, journeys: entries)
        save(snapshot)
        WidgetImagePreparer.shared.prepare(snapshot)
    }

    static func updateUnits() {
        guard var snapshot = JourneySnapshot.load() else { return }
        snapshot.useMetric = useMetric
        save(snapshot)
    }

    /// Switches the Start widget and the control between Start and Stop.
    static func recordingChanged(startedAt: Date?) {
        guard startedAt != RecordingStatus.startedAt else { return }
        RecordingStatus.startedAt = startedAt
        RecordingStatus.distanceText = startedAt.map { _ in
            RecordingStatus.formatDistance(miles: 0, useMetric: useMetric)
        }
        reloadStartWidget()
        reloadControl()
    }

    static func reloadControl() {
        ControlCenter.shared.reloadControls(ofKind: RecordingStatus.controlKind)
    }

    /// iOS allows about 40 to 70 background reloads a day, so they get rarer as the trip gets longer.
    static func distanceChanged(miles: Double, elapsed: TimeInterval, immediately: Bool = false) {
        let interval = min(max(elapsed / 10, 60), 15 * 60)
        guard immediately || Date().timeIntervalSince(lastStartWidgetReload) >= interval else { return }
        let text = RecordingStatus.formatDistance(miles: miles, useMetric: useMetric)
        guard text != RecordingStatus.distanceText else { return }
        RecordingStatus.distanceText = text
        reloadStartWidget()
    }

    private static var lastStartWidgetReload = Date.distantPast

    private static func reloadStartWidget() {
        lastStartWidgetReload = Date()
        WidgetCenter.shared.reloadTimelines(ofKind: RecordingStatus.widgetKind)
    }

    static func clear() {
        JourneySnapshot.clear()
        WidgetImagePreparer.shared.clear()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private static var useMetric: Bool { UserDefaults.standard.bool(forKey: AppConstants.useMetricUnitsKey) }

    private static func save(_ snapshot: JourneySnapshot) {
        guard snapshot != JourneySnapshot.load() else { return }
        snapshot.save()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// A hash of the server address and token, so caches and Spotlight entries from one pairing are
/// never used for another.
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

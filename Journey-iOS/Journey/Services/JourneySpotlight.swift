// Keeps saved journeys in iPhone search (Spotlight) when the user turns it on in Settings. It's
// off by default. Entries carry the account they came from, are rebuilt from each fresh journey
// list, and are all removed when the setting goes off or the pairing changes.
//
// Changes made on the server by another device show up here the next time this phone loads the
// journey list (opening the Journeys tab, or a Siri or Shortcuts action).

import AppIntents
import CoreSpotlight
import CryptoKit
import Foundation
import os.log

final class JourneySpotlight {
    static let shared = JourneySpotlight()

    static let enabledKey = "indexJourneysInSpotlight"
    /// Spotlight takes items in batches; this keeps each call small.
    static let batchSize = 200

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Journey", category: "Spotlight")

    /// What's in the index now: the account it belongs to and a fingerprint per journey ID, so
    /// unchanged journeys aren't sent again and removed ones can be deleted.
    struct State: Codable, Equatable {
        var account: String
        var fingerprints: [String: String]
    }

    /// The work one reconcile has to do.
    struct Plan: Equatable {
        /// Drop everything first: the index belongs to a different account (or none is known).
        var removeEverything: Bool
        var toIndex: [String]
        var toRemove: [String]
    }

    private let defaults: UserDefaults
    private let stateURL: URL
    private var work: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard,
        stateURL: URL = URL.applicationSupportDirectory.appending(path: "spotlight-index.json")
    ) {
        self.defaults = defaults
        self.stateURL = stateURL
    }

    var isEnabled: Bool { defaults.bool(forKey: Self.enabledKey) }

    /// Brings the index in line with a fresh journey list. Does nothing while the setting is off.
    func reconcile(_ journeys: [JourneySummary], account: String) {
        guard isEnabled else { return }
        enqueue { await self.apply(journeys, account: account) }
    }

    /// Removes every journey from search: the setting went off or the pairing changed.
    func removeAll() {
        enqueue {
            do {
                try await CSSearchableIndex.default().deleteAllSearchableItems()
                self.saveState(nil)
            } catch {
                Self.log.error("Couldn't clear the search index: \(error.localizedDescription)")
            }
        }
    }

    nonisolated static func uniqueIdentifier(journeyID: String, account: String) -> String {
        "\(account)/\(journeyID)"
    }

    /// The journey ID in a Spotlight item's identifier, if it belongs to this account.
    nonisolated static func journeyID(fromUniqueIdentifier identifier: String, account: String) -> String? {
        let prefix = "\(account)/"
        guard identifier.hasPrefix(prefix) else { return nil }
        let id = String(identifier.dropFirst(prefix.count))
        return id.isEmpty ? nil : id
    }

    /// Changes whenever something Spotlight shows for the journey changes.
    static func fingerprint(_ journey: JourneySummary) -> String {
        let fields: [String] = [
            journey.name ?? "", journey.startTime ?? "", journey.endTime ?? "", journey.distance ?? "",
            journey.duration ?? "", journey.travelMode ?? "", journey.avgSpeed ?? "",
            String(journey.photoCount ?? 0), journey.cities.joined(separator: "\u{1F}")
        ]
        let digest = SHA256.hash(data: Data(fields.joined(separator: "\u{1E}").utf8))
        return digest.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    static func plan(for journeys: [JourneySummary], account: String, previous: State?) -> Plan {
        let removeEverything = previous?.account != account
        let known = removeEverything ? [:] : previous?.fingerprints ?? [:]
        let current = Set(journeys.map(\.id))
        return Plan(
            removeEverything: removeEverything,
            toIndex: journeys.filter { known[$0.id] != fingerprint($0) }.map(\.id),
            toRemove: known.keys.filter { !current.contains($0) }.sorted()
        )
    }

    private func enqueue(_ job: @escaping () async -> Void) {
        let previous = work
        work = Task {
            await previous?.value
            await job()
        }
    }

    private func apply(_ journeys: [JourneySummary], account: String) async {
        // The setting may have gone off, or the pairing changed, while this waited its turn.
        guard isEnabled, JourneyAccount.current == account else { return }
        let index = CSSearchableIndex.default()
        let previous = loadState()
        let plan = Self.plan(for: journeys, account: account, previous: previous)
        var state = plan.removeEverything ? State(account: account, fingerprints: [:]) : previous ?? State(account: account, fingerprints: [:])
        let byID = Dictionary(journeys.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        do {
            if plan.removeEverything {
                try await index.deleteAllSearchableItems()
                saveState(state)
            }
            if !plan.toRemove.isEmpty {
                try await index.deleteSearchableItems(
                    withIdentifiers: plan.toRemove.map { Self.uniqueIdentifier(journeyID: $0, account: account) }
                )
                for id in plan.toRemove { state.fingerprints[id] = nil }
                saveState(state)
            }
            // Saved after each batch, so an interrupted run picks up where it stopped.
            for start in stride(from: 0, to: plan.toIndex.count, by: Self.batchSize) {
                guard isEnabled, JourneyAccount.current == account else { return }
                let batch = plan.toIndex[start..<min(start + Self.batchSize, plan.toIndex.count)].compactMap { byID[$0] }
                try await index.indexSearchableItems(batch.map { Self.item(for: $0, account: account) })
                for journey in batch { state.fingerprints[journey.id] = Self.fingerprint(journey) }
                saveState(state)
            }
        } catch {
            Self.log.error("Couldn't update the search index: \(error.localizedDescription)")
        }
    }

    private static func item(for journey: JourneySummary, account: String) -> CSSearchableItem {
        let entity = JourneyEntity(summary: journey)
        let item = CSSearchableItem(
            uniqueIdentifier: uniqueIdentifier(journeyID: journey.id, account: account),
            domainIdentifier: account,
            attributeSet: entity.attributeSet
        )
        // Lets the system open the journey through OpenJourneyIntent when the result is tapped.
        associate(entity, with: item)
        return item
    }

    /// Outside an async context, so the call uses the iOS 18 synchronous variant.
    private nonisolated static func associate(_ entity: JourneyEntity, with item: CSSearchableItem) {
        item.associateAppEntity(entity, priority: 0)
    }

    private func loadState() -> State? {
        guard let data = try? Data(contentsOf: stateURL) else { return nil }
        return try? JSONDecoder().decode(State.self, from: data)
    }

    private func saveState(_ state: State?) {
        do {
            guard let state else {
                try? FileManager.default.removeItem(at: stateURL)
                return
            }
            try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(state).write(to: stateURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            Self.log.error("Couldn't save the search index state: \(error.localizedDescription)")
        }
    }
}

// Photos and videos picked while a trip records. They wait here until the trip itself is on the
// server, then move to VideoUploadQueue.

import Foundation
import PhotosUI
import SwiftUI

@Observable
final class JourneyAttachments {
    struct Pick {
        let isVideo: Bool
        let load: @MainActor () async throws -> PickedMedia
    }

    private struct Item: Codable {
        let id: UUID
        let localName: String
        let serverName: String
        let mimeType: String
        let isVideo: Bool
    }

    private struct Trip: Codable {
        var journeyID: String?
        var items: [Item] = []
    }

    private struct PendingImport {
        let id = UUID()
        let tripID: String
        let isVideo: Bool
    }

    private enum Outcome {
        case saved(journeyID: String)
        case notSaved
    }

    private static let journalName = "journal.json"

    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appending(path: "JourneyAttachments", directoryHint: .isDirectory)
    }

    private(set) var importProblem: String?

    private var trips: [String: Trip]
    private var imports: [PendingImport] = []
    // A large video can still be importing when its trip finishes uploading.
    private var outcomes: [String: Outcome] = [:]
    @ObservationIgnored private var isHandingOff = false
    @ObservationIgnored private let directory: URL
    @ObservationIgnored private let queue: VideoUploadQueue

    init(directory: URL = JourneyAttachments.defaultDirectory, queue: VideoUploadQueue = .shared) {
        self.directory = directory
        self.queue = queue
        VideoUploadStorage.prepare(directory)
        trips = Self.loadJournal(in: directory)
    }

    func count(for tripID: String) -> Int {
        let counts = counts(for: tripID)
        return counts.photos + counts.videos
    }

    func label(for tripID: String) -> String? {
        let counts = counts(for: tripID)
        guard counts.photos + counts.videos > 0 else { return nil }
        return JourneyPhoto.describeCounts(photos: counts.photos, videos: counts.videos)
    }

    func journeyID(for tripID: String) -> String? {
        if case .saved(let id) = outcomes[tripID] { return id }
        return nil
    }

    func add(_ items: [PhotosPickerItem], to tripID: String) {
        let picks = items.map { item in
            Pick(isVideo: MediaUploadEncoder.isVideo(item)) { try await MediaUploadEncoder.stage(item) }
        }
        Task { await add(picks, to: tripID) }
    }

    func add(_ picks: [Pick], to tripID: String) async {
        let batch = picks.map { PendingImport(tripID: tripID, isVideo: $0.isVideo) }
        imports += batch
        UploadBackgroundTime.shared.begin()
        defer { UploadBackgroundTime.shared.end() }

        var failures: [String] = []
        for (pick, pending) in zip(picks, batch) where isWanted(pending) {
            do {
                let media = try await pick.load()
                // Removed, or its trip was turned down, while it was importing.
                guard isWanted(pending) else {
                    media.discard()
                    continue
                }
                try keep(media, isVideo: pick.isVideo, for: tripID)
            } catch {
                print("Failed to attach media: \(error)")
                failures.append(error.localizedDescription)
            }
            imports.removeAll { $0.id == pending.id }
        }
        if let reason = failures.first {
            importProblem = picks.count == 1 ? reason : "\(failures.count) of \(picks.count) items couldn't be added. \(reason)"
        }
        await handOff()
    }

    func clearImportProblem() {
        importProblem = nil
    }

    func removeAll(from tripID: String) {
        imports.removeAll { $0.tripID == tripID }
        guard let trip = trips.removeValue(forKey: tripID) else { return }
        saveJournal()
        trip.items.forEach(deleteFile)
    }

    /// Saved to disk before the upload queue forgets the trip, so a crash in between can't separate
    /// the media from its journey.
    func tripSaved(_ tripID: String, as journeyID: String) {
        outcomes[tripID] = .saved(journeyID: journeyID)
        guard trips[tripID] != nil else { return }
        trips[tripID]?.journeyID = journeyID
        saveJournal()
    }

    func tripNotSaved(_ tripID: String) {
        outcomes[tripID] = .notSaved
        removeAll(from: tripID)
    }

    /// Queues the media of every trip that has reached the server.
    func handOff() async {
        guard !isHandingOff else { return }
        isHandingOff = true
        defer { isHandingOff = false }
        while let (tripID, journeyID, item) = nextReady() {
            guard await enqueue(item, journeyID: journeyID) else { break }
            trips[tripID]?.items.removeAll { $0.id == item.id }
            if trips[tripID]?.items.isEmpty == true { trips[tripID] = nil }
            saveJournal()
            deleteFile(item)
        }
        queue.startWaiting()
    }

    /// Call at launch, with the trips that can still upload.
    func removeOrphans(keeping tripIDs: Set<String>) {
        for (tripID, trip) in trips where trip.journeyID == nil && !tripIDs.contains(tripID) {
            trips[tripID] = nil
        }
        saveJournal()
        let keep = Set(trips.values.flatMap(\.items).map(\.localName) + [Self.journalName])
        let manager = FileManager.default
        for name in (try? manager.contentsOfDirectory(atPath: directory.path)) ?? [] where !keep.contains(name) {
            try? manager.removeItem(at: directory.appending(path: name))
        }
    }

    private func counts(for tripID: String) -> (photos: Int, videos: Int) {
        let kinds = (trips[tripID]?.items.map(\.isVideo) ?? []) + imports.filter { $0.tripID == tripID }.map(\.isVideo)
        let videos = kinds.filter { $0 }.count
        return (kinds.count - videos, videos)
    }

    private func isWanted(_ pending: PendingImport) -> Bool {
        if case .notSaved = outcomes[pending.tripID] {
            imports.removeAll { $0.id == pending.id }
            return false
        }
        return imports.contains { $0.id == pending.id }
    }

    private func keep(_ media: PickedMedia, isVideo: Bool, for tripID: String) throws {
        let id = UUID()
        let item = Item(
            id: id,
            localName: "picked-\(id.uuidString).\(media.url.pathExtension)",
            serverName: media.filename,
            mimeType: media.mimeType,
            isVideo: isVideo
        )
        do {
            try FileManager.default.moveItem(at: media.url, to: fileURL(for: item))
        } catch {
            media.discard()
            throw error
        }
        trips[tripID, default: Trip(journeyID: journeyID(for: tripID))].items.append(item)
        saveJournal()
    }

    private func nextReady() -> (tripID: String, journeyID: String, item: Item)? {
        for (tripID, trip) in trips {
            if let journeyID = trip.journeyID, let item = trip.items.first { return (tripID, journeyID, item) }
        }
        return nil
    }

    /// False when nothing can be queued yet; the item then stays for the next try.
    private func enqueue(_ item: Item, journeyID: String) async -> Bool {
        let destination = queue.stagingURL(named: item.localName)
        // Already there when the app was killed after queueing the item but before forgetting it.
        guard !FileManager.default.fileExists(atPath: destination.path) else { return true }
        do {
            // A link rather than a move, so the file is never missing from both places.
            try FileManager.default.linkItem(at: fileURL(for: item), to: destination)
            let media = PickedMedia(url: destination, filename: item.serverName, mimeType: item.mimeType)
            try await queue.enqueueForLater(media, journeyID: journeyID)
            return true
        } catch ChunkedUploadError.server(status: 401, _) {
            return false
        } catch {
            importProblem = "A \(item.isVideo ? "video" : "photo") from your last journey couldn't be uploaded. \(error.localizedDescription)"
            return true
        }
    }

    private func fileURL(for item: Item) -> URL {
        directory.appending(path: item.localName, directoryHint: .notDirectory)
    }

    private func deleteFile(_ item: Item) {
        try? FileManager.default.removeItem(at: fileURL(for: item))
    }

    private func saveJournal() {
        guard let data = try? JSONEncoder().encode(trips) else { return }
        try? data.write(to: directory.appending(path: Self.journalName), options: .atomic)
    }

    private static func loadJournal(in directory: URL) -> [String: Trip] {
        guard let data = try? Data(contentsOf: directory.appending(path: journalName)),
              let trips = try? JSONDecoder().decode([String: Trip].self, from: data) else { return [:] }
        return trips
    }
}

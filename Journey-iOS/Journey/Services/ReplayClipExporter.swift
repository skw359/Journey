import Observation
import QuartzCore
import UIKit

@Observable
final class ReplayClipExporter {
    enum Phase: Equatable {
        case ready
        case loadingPhotos
        case drawing(Double)
        case done(URL)
        case failed(String)
    }

    // Most frames settle in a tick or two; new map tiles take longer, and offline ones never come.
    private static let firstFramePatience: TimeInterval = 8
    private static let framePatience: TimeInterval = 0.4
    private static let totalPatience: TimeInterval = 40

    private(set) var phase = Phase.ready
    private(set) var missingPhotos = 0
    let stage = ReplayClipStage()
    @ObservationIgnored private var work: Task<Void, Never>?

    var isWorking: Bool {
        switch phase {
        case .loadingPhotos, .drawing: true
        case .ready, .done, .failed: false
        }
    }

    func preview(_ timeline: ReplayTimeline, title: String, length: Int) {
        guard !isWorking else { return }
        phase = .ready
        stage.load(ReplayClip(timeline: timeline, photos: [], length: length), title: title, images: [:])
    }

    func export(_ timeline: ReplayTimeline, title: String, photos: [JourneyPhoto], length: Int) {
        guard !isWorking else { return }
        phase = .loadingPhotos
        missingPhotos = 0
        let cancelled = work
        work = Task {
            // Its cleanup would delete this video's file.
            await cancelled?.value
            do {
                try Task.checkCancellation()
                let picked = ReplayClip.pickPhotos(photos, on: timeline, length: length)
                let images = await load(picked)
                try Task.checkCancellation()
                missingPhotos = picked.count - images.count
                let clip = ReplayClip(timeline: timeline, photos: picked.filter { images[$0.id] != nil }, length: length)
                stage.load(clip, title: title, images: images)
                phase = .done(try await draw(clip))
            } catch {
                // stop(because:) has already set the phase.
                if !Task.isCancelled { phase = .failed("The video couldn't be made. Please try again.") }
            }
        }
    }

    func stop(because reason: String? = nil) {
        guard isWorking else { return }
        work?.cancel()
        phase = reason.map { .failed($0) } ?? .ready
        stage.show(at: 0)
    }

    private func load(_ photos: [JourneyPhoto]) async -> [String: UIImage] {
        await withTaskGroup(of: (String, UIImage?).self) { group in
            for photo in photos {
                guard let filename = photo.previewFilename else { continue }
                group.addTask {
                    (photo.id, await JourneyPhotoCache.shared.image(for: filename, maxPixelSize: 1000))
                }
            }
            var images: [String: UIImage] = [:]
            for await (id, image) in group { images[id] = image }
            return images
        }
    }

    private func draw(_ clip: ReplayClip) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "ReplayClips")
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let writer = try ReplayClipWriter(url: folder.appending(path: "Journey Replay.mov"))
        do {
            var patience = Self.totalPatience
            for frame in 0..<clip.frameCount {
                try Task.checkCancellation()
                stage.show(at: Double(frame) / Double(ReplayClip.frameRate))
                if frame == 0 {
                    _ = await settle(within: Self.firstFramePatience)
                } else {
                    patience -= await settle(within: min(Self.framePatience, max(0, patience)))
                }
                try Task.checkCancellation()
                try await writer.append(stage)
                if frame % (ReplayClip.frameRate / 6) == 0 { phase = .drawing(Double(frame) / Double(clip.frameCount)) }
            }
            try await writer.finish()
            try Task.checkCancellation()
            return writer.url
        } catch {
            writer.cancel()
            throw error
        }
    }

    private func settle(within limit: TimeInterval) async -> TimeInterval {
        // The map draws a frame behind; capturing sooner sometimes repeats the last picture.
        await NextFrame.wait()
        await NextFrame.wait()
        let start = CACurrentMediaTime()
        while stage.isMapBusy, CACurrentMediaTime() - start < limit, !Task.isCancelled {
            await NextFrame.wait()
        }
        return CACurrentMediaTime() - start
    }
}

private final class NextFrame: NSObject {
    private let continuation: CheckedContinuation<Void, Never>

    private init(_ continuation: CheckedContinuation<Void, Never>) {
        self.continuation = continuation
    }

    static func wait() async {
        await withCheckedContinuation { continuation in
            let link = CADisplayLink(target: NextFrame(continuation), selector: #selector(step(_:)))
            link.add(to: .main, forMode: .common)
        }
    }

    @objc private func step(_ link: CADisplayLink) {
        link.invalidate()
        continuation.resume()
    }
}

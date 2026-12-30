// Stops the recording trip and sends it to the server, for both the Stop button and Siri. Keeps
// the trip just finished so the Record screen shows it however it was stopped.

import CoreLocation
import Foundation

@Observable
final class JourneyFinisher {
    private(set) var finishedJourney: FinishedJourney?

    private let locationService: LocationService
    private let uploadManager: UploadManager

    init(locationService: LocationService, uploadManager: UploadManager) {
        self.locationService = locationService
        self.uploadManager = uploadManager
    }

    /// Stops the trip and starts its upload. Returns nil when nothing was recording, or when the
    /// zip couldn't be made; the CSV then stays and the next launch recovers it.
    @discardableResult
    func stop() -> FinishedJourney? {
        guard locationService.isRecording else { return nil }

        let tripID = locationService.activeTripID
        let finished = FinishedJourney(
            startedAt: Date().addingTimeInterval(-locationService.duration),
            place: GeocodingService.shared.placeLabel,
            coordinates: locationService.routeCoordinates,
            metrics: RecordingCaption.Metrics(live: locationService),
            attachedMedia: tripID.flatMap(uploadManager.attachments.label)
        )

        guard let zipURL = locationService.stopRecording() else { return nil }

        finishedJourney = finished
        uploadManager.enqueue(fileURL: zipURL, source: "iphone")
        Task {
            // Siri and the Live Activity can stop a trip while the app is in the background.
            UploadBackgroundTime.shared.begin()
            defer { UploadBackgroundTime.shared.end() }
            if let item = uploadManager.queue.first {
                let saved = await uploadManager.upload(item: item)
                showUploadResult(of: item, saved: saved, for: finished.id)
            }
        }
        return finished
    }

    func dismiss() {
        finishedJourney = nil
    }

    private func showUploadResult(of item: UploadQueueItem, saved: Bool, for journeyID: UUID) {
        guard finishedJourney?.id == journeyID else { return }
        let didFail = uploadManager.queue.contains { $0.id == item.id }
        finishedJourney?.journeyID = uploadManager.attachments.journeyID(for: item.tripId)
        finishedJourney?.uploadState = saved ? .saved : (didFail ? .failed : .notSaved)
    }
}

extension RecordingCaption.Metrics {
    /// The trip so far, as the Record screen shows it.
    init(live locationService: LocationService) {
        var elevation: Double?
        if let location = locationService.latestLocation, location.verticalAccuracy >= 0 {
            elevation = location.altitude
        }
        self.init(
            totalSeconds: locationService.totalSeconds,
            distanceMiles: locationService.distanceMiles,
            currentSpeedMph: locationService.currentSpeedMph,
            averageSpeedMph: locationService.averageSpeedMph,
            topSpeedMph: locationService.topSpeedMph,
            pointCount: locationService.pointCount,
            elevationMeters: elevation
        )
    }
}

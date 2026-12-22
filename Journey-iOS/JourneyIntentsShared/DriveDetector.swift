// Decides from motion history whether a drive or ride is under way and worth offering to record.

import Foundation

nonisolated enum DriveDetector {
    nonisolated enum Motion: Equatable {
        case driving, cycling, onFoot, still, unknown
    }

    /// Motion from `start` until the next sample.
    nonisolated struct Sample {
        let start: Date
        let motion: Motion
        var isConfident = true
    }

    nonisolated struct Trip: Equatable {
        let motion: Motion
        let start: Date
    }

    static let minimumMoving: TimeInterval = 180
    /// Stops shorter than this, such as traffic lights, don't end a trip.
    static let longestStop: TimeInterval = 300

    static func currentTrip(in samples: [Sample], at now: Date) -> Trip? {
        var trip: Trip?
        var moving: TimeInterval = 0
        var lastMoved: Date?
        let sorted = samples.sorted { $0.start < $1.start }

        for (index, sample) in sorted.enumerated() {
            let end = index + 1 < sorted.count ? sorted[index + 1].start : now
            if let last = lastMoved, sample.start.timeIntervalSince(last) > longestStop {
                trip = nil
                moving = 0
                lastMoved = nil
            }
            guard sample.isConfident else { continue }
            switch sample.motion {
            case .driving, .cycling:
                if trip?.motion != sample.motion {
                    trip = Trip(motion: sample.motion, start: sample.start)
                    moving = 0
                }
                moving += end.timeIntervalSince(sample.start)
                lastMoved = end
            case .onFoot:
                trip = nil
                moving = 0
                lastMoved = nil
            case .still, .unknown:
                break
            }
        }

        guard let lastMoved, now.timeIntervalSince(lastMoved) <= longestStop, moving >= minimumMoving else { return nil }
        return trip
    }

    /// A trip already under way at the last offer or recording isn't offered again.
    static func isNew(_ trip: Trip, lastHandled: Date?) -> Bool {
        lastHandled.map { trip.start > $0 } ?? true
    }
}

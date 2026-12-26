// The journeys picked to combine, in the order the server will join them.

import Foundation

struct CombinePlan: Identifiable {
    /// The server's limit.
    static let maxJourneys = 50
    private static let largeGap: TimeInterval = 6 * 60 * 60

    let id = UUID()
    let journeys: [JourneySummary]

    init(_ journeys: [JourneySummary]) {
        self.journeys = journeys.sorted { a, b in
            let aStart = a.startDate ?? .distantFuture
            let bStart = b.startDate ?? .distantFuture
            return aStart == bStart ? a.id < b.id : aStart < bStart
        }
    }

    /// The combined journey keeps the earliest one's name unless it's given another.
    var suggestedName: String { journeys.first?.displayName ?? "" }

    /// Time between the end of everything up to this journey and the start of the next one.
    /// Nil if they overlap or a time is missing.
    func gap(after index: Int) -> TimeInterval? {
        guard journeys.indices.contains(index + 1),
              let start = journeys[index + 1].startDate,
              let end = journeys[...index].compactMap(\.completionDate).max(),
              start > end else { return nil }
        return start.timeIntervalSince(end)
    }

    var hasLargeGap: Bool {
        journeys.indices.contains { (gap(after: $0) ?? 0) >= Self.largeGap }
    }

    static func describe(gap: TimeInterval) -> String? {
        guard gap >= 60 else { return nil }
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.unitsStyle = .full
        formatter.maximumUnitCount = 1
        return formatter.string(from: gap).map { "\($0) later" }
    }
}

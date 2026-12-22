// How far the Memories widget's shuffle button has moved on. It lasts until the memory next
// changes by itself.

import Foundation

nonisolated enum MemoryShuffle {
    /// The name from when this was the On This Day widget, so ones already added keep working.
    static let widgetKind = "OnThisDay"

    private static let turnKey = "memoryShuffleTurn"
    private static let countKey = "memoryShuffleCount"
    private static var defaults: UserDefaults? { UserDefaults(suiteName: JourneySnapshot.appGroup) }

    static func skipping(at date: Date) -> Int {
        guard let defaults, defaults.object(forKey: turnKey) as? Date == turnStart(of: date) else { return 0 }
        return defaults.integer(forKey: countKey)
    }

    static func shuffle(at date: Date = .now) {
        let count = skipping(at: date) + 1
        defaults?.set(turnStart(of: date), forKey: turnKey)
        defaults?.set(count, forKey: countKey)
    }

    /// Memories change at midnight, 4, 8, noon, 4 and 8.
    static func turnStart(of date: Date, calendar: Calendar = .current) -> Date {
        let hour = calendar.component(.hour, from: date) / 4 * 4
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date) ?? calendar.startOfDay(for: date)
    }
}

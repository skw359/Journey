// The Heatmap widget's grid: one column per week, brighter for days with more distance.

import Foundation

nonisolated struct TravelHeatmap: Equatable {
    struct Day: Equatable {
        let date: Date
        let miles: Double
        /// 0 for no travel, then 1 to 4 by how the day compares with the others shown.
        let level: Int
    }

    /// Oldest first, each with seven days. Days still to come are nil.
    let weeks: [[Day?]]
    let miles: Double
    let activeDays: Int

    init(journeys: [JourneySnapshot.Entry], weeks count: Int, endingOn date: Date, calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: date)
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: today)?.start,
              let first = calendar.date(byAdding: .weekOfYear, value: 1 - count, to: thisWeek) else {
            (weeks, miles, activeDays) = ([], 0, 0)
            return
        }

        var milesByDay: [Date: Double] = [:]
        for journey in journeys where journey.start >= first && journey.start <= date && journey.miles > 0 {
            milesByDay[calendar.startOfDay(for: journey.start), default: 0] += journey.miles
        }
        let distances = milesByDay.values.sorted()

        weeks = (0..<count).map { week in
            (0..<7).map { weekday in
                guard let day = calendar.date(byAdding: .day, value: week * 7 + weekday, to: first), day <= today else {
                    return nil
                }
                let miles = milesByDay[calendar.startOfDay(for: day)] ?? 0
                return Day(date: day, miles: miles, level: Self.level(of: miles, among: distances))
            }
        }
        miles = distances.reduce(0, +)
        activeDays = distances.count
    }

    private static func level(of miles: Double, among sorted: [Double]) -> Int {
        guard miles > 0, !sorted.isEmpty else { return 0 }
        let atMost = sorted.count { $0 <= miles }
        return min(4, max(1, Int((4 * Double(atMost) / Double(sorted.count)).rounded(.up))))
    }
}

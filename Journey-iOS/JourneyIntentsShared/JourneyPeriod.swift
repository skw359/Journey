// Time ranges Siri and Shortcuts accept for statistics and searches, on both the iPhone and the
// watch. Ranges follow the calendar and time zone of the device that does the counting (the
// iPhone), so a week starts on the user's first weekday and a day survives daylight-saving changes.

import AppIntents
import Foundation

enum JourneyPeriod: String, AppEnum, CaseIterable {
    case today
    case yesterday
    case thisWeek
    case lastWeek
    case past7Days
    case thisMonth
    case lastMonth
    case thisYear
    case lastYear
    case allTime

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Period"

    static let caseDisplayRepresentations: [JourneyPeriod: DisplayRepresentation] = [
        .today: DisplayRepresentation(title: "Today"),
        .yesterday: DisplayRepresentation(title: "Yesterday"),
        .thisWeek: DisplayRepresentation(title: "This Week"),
        .lastWeek: DisplayRepresentation(title: "Last Week", synonyms: ["The Last Week", "Previous Week"]),
        .past7Days: DisplayRepresentation(title: "Past 7 Days", synonyms: ["The Past 7 Days", "The Last 7 Days", "Last 7 Days", "The Past Week", "The Last Seven Days"]),
        .thisMonth: DisplayRepresentation(title: "This Month"),
        .lastMonth: DisplayRepresentation(title: "Last Month", synonyms: ["The Last Month", "Previous Month"]),
        .thisYear: DisplayRepresentation(title: "This Year"),
        .lastYear: DisplayRepresentation(title: "Last Year", synonyms: ["Previous Year"]),
        .allTime: DisplayRepresentation(title: "All Time", synonyms: ["Ever", "Overall", "In Total"])
    ]

    /// The range as a half-open interval (start inclusive, end exclusive), or nil for all time.
    func interval(now: Date = .now, calendar: Calendar = .current) -> DateInterval? {
        func unit(_ component: Calendar.Component, offset: Int) -> DateInterval? {
            guard let day = calendar.date(byAdding: component, value: offset, to: now) else { return nil }
            return calendar.dateInterval(of: component, for: day)
        }
        switch self {
        case .allTime: return nil
        case .today: return unit(.day, offset: 0)
        case .yesterday: return unit(.day, offset: -1)
        case .thisWeek: return unit(.weekOfYear, offset: 0)
        case .lastWeek: return unit(.weekOfYear, offset: -1)
        case .thisMonth: return unit(.month, offset: 0)
        case .lastMonth: return unit(.month, offset: -1)
        case .thisYear: return unit(.year, offset: 0)
        case .lastYear: return unit(.year, offset: -1)
        case .past7Days:
            // Today and the six days before it, as whole calendar days.
            guard let today = calendar.dateInterval(of: .day, for: now),
                  let start = calendar.date(byAdding: .day, value: -6, to: today.start) else { return nil }
            return DateInterval(start: start, end: today.end)
        }
    }

    /// Fits "You took 4 journeys ___" and "No journeys ___".
    var spokenRange: String {
        switch self {
        case .today: "today"
        case .yesterday: "yesterday"
        case .thisWeek: "this week"
        case .lastWeek: "last week"
        case .past7Days: "in the past 7 days"
        case .thisMonth: "this month"
        case .lastMonth: "last month"
        case .thisYear: "this year"
        case .lastYear: "last year"
        case .allTime: "in total"
        }
    }
}

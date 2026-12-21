// GET /api/year-in-review; an empty year has only `empty`, `year` and `years`.

import Foundation

struct YearReview: Decodable {
    struct YearCount: Decodable, Hashable {
        let year: Int
        let journeys: Int
    }

    struct Partial: Decodable {
        let through: String
    }

    struct Totals: Decodable {
        let distanceMiles: Double
        let journeys: Int
        let activeDays: Int
        let movingTimeMs: Double
    }

    struct Day: Decodable {
        let date: String
        let distanceMiles: Double
        let journeys: Int
    }

    struct LongestJourney: Decodable {
        let name: String?
        let distanceMiles: Double
    }

    struct Month: Decodable, Identifiable {
        let month: String
        let distanceMiles: Double
        let journeys: Int
        let activeDays: Int
        let future: Bool?
        var id: String { month }
    }

    struct Mode: Decodable, Identifiable {
        let mode: String
        let distanceMiles: Double
        let journeys: Int
        var id: String { mode }
    }

    struct Places: Decodable {
        let count: Int
        let newCount: Int
        let newNames: [String]
        let missing: Int
        let missingBefore: Int
    }

    struct Ground: Decodable {
        let cells: Int
        let newCells: Int
    }

    struct States: Decodable {
        let visited: [String]
        let newStates: [String]
    }

    struct Streak: Decodable {
        let days: Int
    }

    struct Spirit: Decodable {
        let name: String
        let trait: String
    }

    struct Photo: Decodable, Identifiable {
        let month: String
        let filename: String
        let monthPhotoCount: Int
        var id: String { month }
    }

    let empty: Bool
    let year: Int
    let years: [YearCount]
    let partial: Partial?
    let hasHistoryBefore: Bool?
    let totals: Totals?
    let longestDay: Day?
    let longestJourney: LongestJourney?
    let months: [Month]?
    let busiestMonth: Month?
    let modes: [Mode]?
    let topMode: Mode?
    let unknownModeJourneys: Int?
    let cities: Places?
    let ground: Ground?
    let states: States?
    let streak: Streak?
    let spiritAnimal: Spirit?
    let photos: [Photo]?
}

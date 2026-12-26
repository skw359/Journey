// Travel modes for Siri and Shortcuts on the iPhone and the watch. Raw values are the server's
// (PATCH /api/routes/:id/travel-mode).

import AppIntents

enum JourneyTravelMode: String, AppEnum, CaseIterable {
    case foot
    case scooter
    case drive
    case train
    case metro
    case flight

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Travel Mode"

    static let caseDisplayRepresentations: [JourneyTravelMode: DisplayRepresentation] = [
        .foot: DisplayRepresentation(title: "Walk", synonyms: ["Walking", "Walks", "On Foot", "A Walk"]),
        .scooter: DisplayRepresentation(title: "Micromobility", synonyms: ["Micromobility Ride", "Micromobility Rides", "Scooter", "Scooter Ride", "Scooter Rides", "Scooters", "Scootering", "Bike", "Bike Ride", "Bike Rides", "Biking", "Cycling"]),
        .drive: DisplayRepresentation(title: "Drive", synonyms: ["Driving", "Drives", "A Drive", "Car", "Road Trip", "Road Trips"]),
        .train: DisplayRepresentation(title: "Train", synonyms: ["Trains", "Train Ride", "Train Rides", "Rail"]),
        .metro: DisplayRepresentation(title: "Metro", synonyms: ["Subway", "Metro Ride", "Metro Rides", "Underground", "Tube"]),
        .flight: DisplayRepresentation(title: "Flight", synonyms: ["Flights", "Flying", "A Flight", "Plane", "Plane Trip"])
    ]

    /// "You drove 38.4 miles".
    var pastTenseVerb: String {
        switch self {
        case .foot: "walked"
        case .scooter: "rode"
        case .drive: "drove"
        case .train: "took the train"
        case .metro: "took the metro"
        case .flight: "flew"
        }
    }

    /// "Marked it as a drive."
    var withArticle: String {
        switch self {
        case .foot: "a walk"
        case .scooter: "a micromobility ride"
        case .drive: "a drive"
        case .train: "a train ride"
        case .metro: "a metro ride"
        case .flight: "a flight"
        }
    }

    /// "3 drives".
    func counted(_ count: Int) -> String {
        let noun: String = switch self {
        case .foot: count == 1 ? "walk" : "walks"
        case .scooter: count == 1 ? "micromobility ride" : "micromobility rides"
        case .drive: count == 1 ? "drive" : "drives"
        case .train: count == 1 ? "train ride" : "train rides"
        case .metro: count == 1 ? "metro ride" : "metro rides"
        case .flight: count == 1 ? "flight" : "flights"
        }
        return "\(count) \(noun)"
    }
}

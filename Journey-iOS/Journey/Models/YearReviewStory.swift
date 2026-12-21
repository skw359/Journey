// Year in Review copy and values, ported from the web's yearReviewStory.js.

import Foundation

enum YearReviewFormat {
    static func number(_ value: Double, digits: Int = 0) -> String {
        value.formatted(.number.precision(.fractionLength(digits)))
    }

    static func distanceDigits(_ value: Double) -> Int {
        abs(value) >= 100 ? 0 : 1
    }

    static func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String {
        "\(number(Double(n))) \(n == 1 ? one : (many ?? one + "s"))"
    }

    static func compactDuration(milliseconds: Double) -> String {
        var seconds = Int(milliseconds / 1000)
        let days = seconds / 86_400
        seconds %= 86_400
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        var parts: [String] = []
        if days > 0 { parts.append("\(number(Double(days)))d") }
        if hours > 0 { parts.append("\(hours)h") }
        if minutes > 0 || parts.isEmpty { parts.append("\(minutes)m") }
        return parts.joined(separator: " ")
    }

    // Civil dates: formatted in UTC so they don't shift.
    private static func civil(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts.count > 2 ? parts[2] : 1))
    }

    private static func format(_ key: String, template: String) -> String {
        guard let date = civil(key) else { return key }
        let formatter = DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }

    static func monthName(_ key: String) -> String { format(key, template: "MMMM") }
    static func monthShort(_ key: String) -> String { format(key, template: "MMM") }
    static func monthLetter(_ key: String) -> String { format(key, template: "MMMMM") }
    static func dayLabel(_ key: String) -> String { format(key, template: "MMMMd") }
    static func weekday(_ key: String) -> String { format(key, template: "EEEE") }
}

// Earth and Moon figures match Fun Stats.
enum DistanceYardsticks {
    static let earthCircumferenceMiles = 24901.0
    static let moonDistanceMiles = 238900.0

    struct City {
        let name: String
        let lat: Double
        let lon: Double
    }

    struct Pair {
        let from: String
        let to: String
        let miles: Double
    }

    private static let sanFrancisco = City(name: "San Francisco", lat: 37.7749, lon: -122.4194)
    private static let sanJose = City(name: "San Jose", lat: 37.3382, lon: -121.8863)
    private static let newYork = City(name: "New York", lat: 40.7128, lon: -74.006)
    private static let philadelphia = City(name: "Philadelphia", lat: 39.9526, lon: -75.1652)
    private static let losAngeles = City(name: "Los Angeles", lat: 34.0522, lon: -118.2437)
    private static let sanDiego = City(name: "San Diego", lat: 32.7157, lon: -117.1611)
    private static let seattle = City(name: "Seattle", lat: 47.6062, lon: -122.3321)
    private static let portland = City(name: "Portland", lat: 45.5152, lon: -122.6784)
    private static let boston = City(name: "Boston", lat: 42.3601, lon: -71.0589)
    private static let london = City(name: "London", lat: 51.5074, lon: -0.1278)
    private static let paris = City(name: "Paris", lat: 48.8566, lon: 2.3522)
    private static let lasVegas = City(name: "Las Vegas", lat: 36.1699, lon: -115.1398)
    private static let chicago = City(name: "Chicago", lat: 41.8781, lon: -87.6298)
    private static let rome = City(name: "Rome", lat: 41.9028, lon: 12.4964)
    private static let miami = City(name: "Miami", lat: 25.7617, lon: -80.1918)
    private static let denver = City(name: "Denver", lat: 39.7392, lon: -104.9903)
    private static let honolulu = City(name: "Honolulu", lat: 21.3069, lon: -157.8583)
    private static let tokyo = City(name: "Tokyo", lat: 35.6762, lon: 139.6503)
    private static let sydney = City(name: "Sydney", lat: -33.8688, lon: 151.2093)

    static let pairs: [Pair] = [
        (sanFrancisco, sanJose), (newYork, philadelphia), (losAngeles, sanDiego), (seattle, portland),
        (newYork, boston), (london, paris), (losAngeles, lasVegas), (sanFrancisco, losAngeles),
        (paris, rome), (newYork, chicago), (newYork, miami), (newYork, denver), (newYork, losAngeles),
        (losAngeles, honolulu), (london, newYork), (newYork, tokyo), (london, sydney),
    ]
    .map { Pair(from: $0.0.name, to: $0.1.name, miles: greatCircleMiles($0.0, $0.1)) }
    .sorted { $0.miles < $1.miles }

    static func greatCircleMiles(_ a: City, _ b: City) -> Double {
        let rad = Double.pi / 180
        let dLat = (b.lat - a.lat) * rad
        let dLon = (b.lon - a.lon) * rad
        let h = pow(sin(dLat / 2), 2) + cos(a.lat * rad) * cos(b.lat * rad) * pow(sin(dLon / 2), 2)
        return 2 * 3958.8 * asin(min(1, sqrt(h)))
    }

    static func pair(for miles: Double) -> Pair? {
        pairs.last { $0.miles <= miles }
    }

    static func timesPhrase(_ times: Double) -> String? {
        guard times >= 1.15 else { return nil }
        if times < 1.95 { return "\(YearReviewFormat.number(times, digits: 1)) times over" }
        if times < 2.05 { return "twice over" }
        return "\(YearReviewFormat.number((times * 10).rounded(.down) / 10, digits: 1)) times over"
    }
}

struct YearReviewStory {
    struct Comparison {
        let from: String
        let to: String
        let times: String?
        let note: String
    }

    struct Earth {
        let laps: Double
        let figure: Double
        let figureDigits: Int
        let isPercent: Bool
        let phrase: String
        let moon: String
        let note: String
    }

    struct BigDay {
        let date: String
        let headline: String
        let value: Double
        let journeys: Int
    }

    struct BusiestMonth {
        let month: String
        let name: String
        let distance: String
        let journeys: Int
        let activeDays: Int
        let share: Double
    }

    struct TopMode {
        let mode: String
        let headline: String
        let short: String
        let share: Double
        let journeys: Int
    }

    struct Discoveries {
        let count: Int
        let label: String
        let kicker: String
        let sub: String
        let names: [String]
        let more: Int
        let caveats: [String]
    }

    let year: Int
    let partial: String?
    let distance: Double
    let unit: String
    let journeys: Int
    let activeDays: Int
    let movingTimeMs: Double
    let comparison: Comparison?
    let earth: Earth?
    let bigDay: BigDay?
    let longestJourney: String?
    let busiest: BusiestMonth?
    let topMode: TopMode?
    let discoveries: Discoveries?
    let useMetric: Bool

    init?(review: YearReview, useMetric: Bool) {
        guard !review.empty, let totals = review.totals else { return nil }
        self.useMetric = useMetric
        let unit = JourneyUnits.distanceUnit(useMetric: useMetric)
        let convert = { (miles: Double) in JourneyUnits.distance(fromMiles: miles, useMetric: useMetric) }
        let distText = { (miles: Double) -> String in
            let value = convert(miles)
            return "\(YearReviewFormat.number(value, digits: YearReviewFormat.distanceDigits(value))) \(unit)"
        }

        year = review.year
        partial = review.partial.map { "So far, through \(YearReviewFormat.dayLabel($0.through))" }
        distance = convert(totals.distanceMiles)
        self.unit = unit
        journeys = totals.journeys
        activeDays = totals.activeDays
        movingTimeMs = totals.movingTimeMs

        let miles = totals.distanceMiles
        let laps = miles / DistanceYardsticks.earthCircumferenceMiles
        // A full lap or more is the Earth page's.
        if laps < 1, let pair = DistanceYardsticks.pair(for: miles) {
            comparison = Comparison(
                from: pair.from,
                to: pair.to,
                times: DistanceYardsticks.timesPhrase(miles / pair.miles),
                note: "\(distText(pair.miles)) in a straight line between city centers."
            )
        } else {
            comparison = nil
        }
        earth = miles > 0 ? Self.earth(miles: miles, laps: laps, distText: distText) : nil

        if let day = review.longestDay, day.distanceMiles > 0 {
            bigDay = BigDay(
                date: day.date,
                headline: "\(YearReviewFormat.weekday(day.date)), \(YearReviewFormat.dayLabel(day.date))",
                value: convert(day.distanceMiles),
                journeys: day.journeys
            )
        } else {
            bigDay = nil
        }

        // Uploads stay "Journey - <date> - <time>" until renamed.
        if let longest = review.longestJourney, longest.distanceMiles > 0 {
            if let name = longest.name, !name.isEmpty, !name.hasPrefix("Journey - ") {
                longestJourney = "Your longest single journey this year: \(name), \(distText(longest.distanceMiles))."
            } else {
                longestJourney = "Your longest single journey this year covered \(distText(longest.distanceMiles))."
            }
        } else {
            longestJourney = nil
        }

        if let month = review.busiestMonth, month.distanceMiles > 0 {
            busiest = BusiestMonth(
                month: month.month,
                name: YearReviewFormat.monthName(month.month),
                distance: distText(month.distanceMiles),
                journeys: month.journeys,
                activeDays: month.activeDays,
                share: miles > 0 ? month.distanceMiles / miles : 0
            )
        } else {
            busiest = nil
        }

        if let mode = review.topMode {
            let phrase = Self.modePhrase(mode.mode)
            topMode = TopMode(
                mode: mode.mode,
                headline: phrase.headline,
                short: phrase.short,
                share: miles > 0 ? mode.distanceMiles / miles : 0,
                journeys: mode.journeys
            )
        } else {
            topMode = nil
        }

        discoveries = Self.discoveries(review)
    }

    static func modePhrase(_ mode: String) -> (short: String, headline: String) {
        switch mode {
        case "drive": return ("Driving", "Mostly by car")
        case "foot": return ("On foot", "Mostly on foot")
        case "scooter": return ("Scooter & bike", "Mostly on two wheels")
        case "train": return ("Train", "Mostly by train")
        case "metro": return ("Metro", "Mostly by metro")
        case "flight": return ("Flying", "Mostly in the air")
        default: return ("Unknown", "On the move")
        }
    }

    static func modeSymbol(_ mode: String) -> String {
        switch mode {
        case "foot": return "figure.walk"
        case "scooter": return "bicycle"
        case "train": return "tram.fill"
        case "metro": return "tram.tunnel.fill"
        case "flight": return "airplane"
        default: return "car.fill"
        }
    }

    // Enough decimals not to round to 0.
    private static func percent(_ share: Double) -> (value: Double, digits: Int) {
        let pct = share * 100
        return (pct, pct >= 10 ? 0 : pct >= 1 ? 1 : 2)
    }

    private static func earth(miles: Double, laps: Double, distText: (Double) -> String) -> Earth {
        let moonShare = miles / DistanceYardsticks.moonDistanceMiles
        let moon: String
        if moonShare >= 1 {
            moon = moonShare >= 1.95
                ? "That’s far enough to reach the Moon, \(YearReviewFormat.number(moonShare, digits: 1)) times over."
                : "That’s far enough to reach the Moon."
        } else {
            let p = percent(moonShare)
            moon = "And \(YearReviewFormat.number(p.value, digits: p.digits))% of the way to the Moon."
        }
        let note = "The equator is \(distText(DistanceYardsticks.earthCircumferenceMiles)) around; the Moon is \(distText(DistanceYardsticks.moonDistanceMiles)) away on average."
        if laps >= 1 {
            return Earth(laps: laps, figure: laps, figureDigits: 1, isPercent: false,
                         phrase: laps < 1.05 ? "time around the world" : "times around the world",
                         moon: moon, note: note)
        }
        let p = percent(laps)
        return Earth(laps: laps, figure: p.value, figureDigits: p.digits, isPercent: true,
                     phrase: "of the way around the world", moon: moon, note: note)
    }

    // New cities once looked up, else new map squares.
    private static func discoveries(_ review: YearReview) -> Discoveries? {
        guard let cities = review.cities, let ground = review.ground else { return nil }
        let history = review.hasHistoryBefore ?? false
        var caveats: [String] = []
        let groundInstead = history && cities.newCount == 0 && ground.newCells > 0
        if cities.count > 0 && !groundInstead {
            if cities.missing > 0 {
                caveats.append("\(YearReviewFormat.plural(cities.missing, "journey")) from this year still \(cities.missing == 1 ? "needs its" : "need their") cities looked up, so this may grow.")
            }
            if history && cities.missingBefore > 0 {
                caveats.append("Some earlier journeys haven’t had their cities looked up, so a few of these may be repeats.")
            }
            if history {
                let sub = cities.newCount == 0
                    ? "\(YearReviewFormat.plural(cities.count, "city", "cities")) in all. Every one was a familiar place."
                    : "\(YearReviewFormat.plural(cities.count, "city", "cities")) in all. \(cities.newCount == 1 ? "One was" : "\(YearReviewFormat.number(Double(cities.newCount))) were") new to your map."
                return Discoveries(count: cities.newCount, label: cities.newCount == 1 ? "new city" : "new cities",
                                   kicker: "New on your map", sub: sub, names: cities.newNames,
                                   more: max(0, cities.newCount - cities.newNames.count), caveats: caveats)
            }
            return Discoveries(count: cities.count, label: cities.count == 1 ? "city" : "cities",
                               kicker: "On your map", sub: "Your first year on Journey, so every one is new to your map.",
                               names: cities.newNames, more: max(0, cities.count - cities.newNames.count), caveats: caveats)
        }
        guard ground.cells > 0 else { return nil }
        let count = history ? ground.newCells : ground.cells
        return Discoveries(count: count, label: count == 1 ? "new map square" : "new map squares",
                           kicker: "New ground",
                           sub: "Squares about a kilometer across that you crossed for the first time\(history ? "" : " on Journey").",
                           names: [], more: 0,
                           caveats: cities.missing > 0 ? ["Look up cities in Fun Stats on the web to see the places by name."] : [])
    }
}

// A saved journey as Siri, Shortcuts and Spotlight see it. It's a thin copy of JourneySummary,
// keyed by the server's journey ID, so renaming a journey keeps the same entity.

import AppIntents
import CoreSpotlight
import Foundation

struct JourneyEntity: AppEntity, IndexedEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Journey",
        numericFormat: "\(placeholder: .int) journeys"
    )

    static let defaultQuery = JourneyEntityQuery()

    let id: String

    @Property(title: "Name")
    var name: String

    @Property(title: "Start Date")
    var startDate: Date?

    @Property(title: "End Date")
    var endDate: Date?

    @Property(title: "Distance")
    var distance: Measurement<UnitLength>?

    @Property(title: "Duration")
    var duration: Measurement<UnitDuration>?

    @Property(title: "Average Speed")
    var averageSpeed: Measurement<UnitSpeed>?

    @Property(title: "Travel Mode")
    var travelMode: JourneyTravelMode?

    @Property(title: "Origin")
    var origin: String?

    @Property(title: "Destination")
    var destination: String?

    @Property(title: "Cities")
    var cities: [String]

    @Property(title: "Photo Count")
    var photoCount: Int

    /// "Ellicott City → Washington · Dec 7, 2026 at 3:04 PM": route and time tell apart journeys
    /// with the same name.
    let subtitle: String

    init(summary: JourneySummary) {
        id = summary.id
        subtitle = Self.makeSubtitle(for: summary)
        name = summary.displayName
        startDate = summary.startDate
        endDate = summary.endDate
        distance = summary.distanceMiles.map { Measurement(value: $0, unit: .miles) }
        duration = summary.durationSeconds.map { Measurement(value: Double($0), unit: .seconds) }
        averageSpeed = summary.avgSpeed.flatMap(Double.init).map { Measurement(value: $0, unit: .milesPerHour) }
        travelMode = summary.mode
        origin = summary.origin
        destination = summary.destination
        cities = summary.cities
        photoCount = summary.photoCount ?? 0
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(subtitle)",
            image: DisplayRepresentation.Image(systemName: Self.symbol(for: travelMode))
        )
    }

    /// What Spotlight shows and searches: name, cities, mode, dates and totals. Never coordinates,
    /// the route, named places along it, notes or photos.
    var attributeSet: CSSearchableItemAttributeSet {
        let set = CSSearchableItemAttributeSet(contentType: .content)
        set.title = name
        set.displayName = name
        set.contentDescription = subtitle
        set.keywords = cities + [travelMode.map { String(localized: $0.localizedStringResource) } ?? "Journey", "Journey", "Trip"]
        set.contentCreationDate = endDate ?? startDate
        set.startDate = startDate
        set.endDate = endDate
        return set
    }

    static func makeSubtitle(for summary: JourneySummary) -> String {
        var parts: [String] = []
        if let route = route(of: summary) { parts.append(route) }
        if let date = summary.completionDate {
            parts.append(date.formatted(date: .abbreviated, time: .shortened))
        }
        if parts.isEmpty, let mode = summary.mode {
            parts.append(String(localized: mode.localizedStringResource))
        }
        return parts.joined(separator: " \u{00B7} ")
    }

    private static func route(of summary: JourneySummary) -> String? {
        guard let origin = summary.origin else { return nil }
        guard let destination = summary.destination, destination != origin else { return origin }
        return "\(origin) \u{2192} \(destination)"
    }

    static func symbol(for mode: JourneyTravelMode?) -> String {
        switch mode {
        case .foot: "figure.walk"
        case .scooter: "scooter"
        case .drive: "car.fill"
        case .train: "tram.fill"
        case .metro: "tram.tunnel.fill"
        case .flight: "airplane"
        case nil: "point.bottomleft.forward.to.point.topright.scurvepath"
        }
    }
}

/// Finds journeys for Siri and Shortcuts: by ID, by spoken or typed text, and by the conditions in
/// the Shortcuts Find Journeys action.
struct JourneyEntityQuery: EntityStringQuery, EntityPropertyQuery {
    static let suggestionCount = 10

    @MainActor
    func entities(for identifiers: [JourneyEntity.ID]) async throws -> [JourneyEntity] {
        let catalog = JourneyCatalog.shared
        do {
            var journeys = try await catalog.journeys()
            let wanted = Set(identifiers)
            if !wanted.isSubset(of: journeys.map(\.id)) {
                // A cached list may predate a journey that was just saved.
                journeys = try await catalog.journeys(maxAge: 0)
            }
            let byID = Dictionary(journeys.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            // IDs that aren't in this account's list (deleted, or another account's) resolve to nothing.
            return identifiers.compactMap { byID[$0] }.map(JourneyEntity.init)
        } catch {
            throw JourneyIntentError(error)
        }
    }

    @MainActor
    func suggestedEntities() async throws -> [JourneyEntity] {
        try await search { Array(JourneySearch.sorted($0, by: .latest).prefix(Self.suggestionCount)) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [JourneyEntity] {
        try await search { journeys in
            JourneySearch.sorted(journeys.filter { JourneySearch.matches($0, text: string) }, by: .latest)
        }
    }

    static let findIntentDescription: IntentDescription? = IntentDescription(
        "Finds saved journeys by name, city, travel mode, date, distance or duration.",
        categoryName: "Journeys"
    )

    static let properties = QueryProperties {
        Property(\JourneyEntity.$name) {
            ContainsComparator { JourneyCriterion.nameContains($0) }
            EqualToComparator { JourneyCriterion.nameIs($0) }
        }
        Property(\JourneyEntity.$cities) {
            ContainsComparator { JourneyCriterion.passesThrough($0) }
        }
        Property(\JourneyEntity.$origin) {
            ContainsComparator { JourneyCriterion.startsIn($0) }
        }
        Property(\JourneyEntity.$destination) {
            ContainsComparator { JourneyCriterion.endsIn($0) }
        }
        Property(\JourneyEntity.$travelMode) {
            EqualToComparator { JourneyCriterion.mode($0) }
            NotEqualToComparator { JourneyCriterion.notMode($0) }
        }
        Property(\JourneyEntity.$endDate) {
            IsBetweenComparator { JourneyCriterion.finishedBetween($0, $1) }
            LessThanComparator { JourneyCriterion.finishedBefore($0) }
            GreaterThanComparator { JourneyCriterion.finishedAfter($0) }
        }
        Property(\JourneyEntity.$distance) {
            GreaterThanComparator { JourneyCriterion.longerThan($0) }
            LessThanComparator { JourneyCriterion.shorterThan($0) }
        }
        Property(\JourneyEntity.$duration) {
            GreaterThanComparator { JourneyCriterion.lastedLongerThan($0) }
            LessThanComparator { JourneyCriterion.lastedShorterThan($0) }
        }
    }

    static let sortingOptions = SortingOptions {
        SortableBy(\JourneyEntity.$endDate)
        SortableBy(\JourneyEntity.$distance)
        SortableBy(\JourneyEntity.$duration)
        SortableBy(\JourneyEntity.$name)
    }

    @MainActor
    func entities(
        matching comparators: [JourneyCriterion],
        mode: ComparatorMode,
        sortedBy: [Sort<JourneyEntity>],
        limit: Int?
    ) async throws -> [JourneyEntity] {
        try await search { journeys in
            var found = journeys.filter { journey in
                if comparators.isEmpty { return true }
                switch mode {
                case .and: return comparators.allSatisfy { $0.matches(journey) }
                case .or: return comparators.contains { $0.matches(journey) }
                }
            }
            found = Self.sorted(found, by: sortedBy)
            if let limit { found = Array(found.prefix(max(limit, 0))) }
            return found
        }
    }

    enum SortKey {
        case finished
        case distance
        case duration
        case name

        init(_ property: PartialKeyPath<JourneyEntity>) {
            switch property {
            case \JourneyEntity.$distance: self = .distance
            case \JourneyEntity.$duration: self = .duration
            case \JourneyEntity.$name: self = .name
            default: self = .finished
            }
        }
    }

    /// Sorts by the first chosen property; newest first when nothing is chosen.
    static func sorted(_ journeys: [JourneySummary], by sorts: [Sort<JourneyEntity>]) -> [JourneySummary] {
        guard let sort = sorts.first else { return JourneySearch.sorted(journeys, by: .latest) }
        return sorted(journeys, by: SortKey(sort.by), ascending: sort.order == .ascending)
    }

    static func sorted(_ journeys: [JourneySummary], by key: SortKey, ascending: Bool) -> [JourneySummary] {
        func ordered<T: Comparable>(_ value: (JourneySummary) -> T?) -> [JourneySummary] {
            journeys.sorted { a, b in
                // Journeys without the value go last either way.
                switch (value(a), value(b)) {
                case let (x?, y?) where x != y: return ascending ? x < y : x > y
                case (nil, _?): return false
                case (_?, nil): return true
                default: return JourneyCatalog.isOrderedBefore(b, a)
                }
            }
        }
        switch key {
        case .finished: return ordered(\.completionDate)
        case .distance: return ordered(\.distanceMiles)
        case .duration: return ordered(\.durationSeconds)
        case .name: return ordered { JourneySearch.normalized($0.displayName) }
        }
    }

    @MainActor
    private func search(_ pick: @escaping ([JourneySummary]) -> [JourneySummary]) async throws -> [JourneyEntity] {
        do {
            let journeys = try await JourneyCatalog.shared.journeys()
            return pick(journeys).map(JourneyEntity.init)
        } catch {
            throw JourneyIntentError(error)
        }
    }
}

// The Memories widget: a past journey's photo or map, from this day in an earlier year if possible.

import AppIntents
import SwiftUI
import WidgetKit

nonisolated struct MemoryEntry: TimelineEntry {
    let date: Date
    let snapshot: JourneySnapshot?
    var memory: JourneyMemory?
    var picture: WidgetPicture?
}

/// Only the next few changes at a time, because each entry carries a picture.
nonisolated struct MemoryProvider: TimelineProvider {
    func placeholder(in context: Context) -> MemoryEntry {
        entry(at: .now, snapshot: .sample, in: context)
    }

    func getSnapshot(in context: Context, completion: @escaping (MemoryEntry) -> Void) {
        completion(entry(at: .now, snapshot: .load(orSampleIf: context.isPreview), in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<MemoryEntry>) -> Void) {
        let snapshot = JourneySnapshot.load()
        let now = Date.now
        let turn = MemoryShuffle.turnStart(of: now)
        // Four hours on, moved to the start of its turn in case the clocks change.
        let next = [4.5, 8.5].map { MemoryShuffle.turnStart(of: turn.addingTimeInterval($0 * 3600)) }
        let entries = ([now] + next.filter { $0 > now }).map { entry(at: $0, snapshot: snapshot, in: context) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }

    private func entry(at date: Date, snapshot: JourneySnapshot?, in context: Context) -> MemoryEntry {
        let isLockScreen = context.family == .accessoryRectangular
        let shape = WidgetImages.Shape.fitting(context.displaySize)
        var memories = snapshot?.memories(on: date) ?? []
        if !isLockScreen {
            // Pictures run out if the app hasn't been opened for a week.
            let ready = memories.filter {
                $0.isAnniversary || WidgetImages.pictureName(for: $0.entry, shape: shape, preferPhoto: true) != nil
            }
            if !ready.isEmpty { memories = ready }
        }
        let memory = JourneySnapshot.memory(from: memories, at: date, skipping: MemoryShuffle.skipping(at: date))
        let picture = isLockScreen ? nil : memory.flatMap {
            WidgetImages.picture(for: $0.entry, filling: context.displaySize, scale: 2, preferPhoto: true)
        }
        return MemoryEntry(date: date, snapshot: snapshot, memory: memory, picture: picture)
    }
}

struct ShuffleMemoryIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Another Memory"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        MemoryShuffle.shuffle()
        return .result()
    }
}

struct MemoriesWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: MemoryShuffle.widgetKind, provider: MemoryProvider()) { entry in
            MemoriesView(entry: entry)
        }
        .configurationDisplayName("Memories")
        .description("Past journeys, from this day in an earlier year when there is one.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
        .disfavoredLocations([.carPlay], for: [.systemSmall])
        .contentMarginsDisabled()
    }
}

private struct MemoriesView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MemoryEntry

    var body: some View {
        if let snapshot = entry.snapshot, let memory = entry.memory {
            Group {
                if family == .accessoryRectangular {
                    lockScreen(memory, snapshot: snapshot)
                } else {
                    PictureCard(
                        picture: entry.picture,
                        label: memory.label,
                        title: memory.entry.name,
                        detail: detail(memory, snapshot: snapshot)
                    ) {
                        shuffleButton
                    }
                }
            }
            .widgetURL(JourneySnapshot.url(forJourney: memory.entry.id))
        } else {
            OpenAppNote(text: entry.snapshot == nil ? "Open Journey" : "No memories yet.")
                .containerBackground(.black, for: .widget)
        }
    }

    private func lockScreen(_ memory: JourneyMemory, snapshot: JourneySnapshot) -> some View {
        VStack(alignment: .leading) {
            Text(memory.label).font(.caption2.bold()).widgetAccentable()
            Text(memory.entry.name).font(.headline).privacySensitive()
            Text(detail(memory, snapshot: snapshot)).font(.caption).privacySensitive()
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(.clear, for: .widget)
    }

    /// The city if the name doesn't already say it, then the distance, and the date where it fits.
    private func detail(_ memory: JourneyMemory, snapshot: JourneySnapshot) -> String {
        let journey = memory.entry
        // A small map has no room for the city.
        let hidesPlace = family == .systemSmall && entry.picture?.isPhoto == false
        let place = hidesPlace ? nil : journey.place.flatMap { journey.name.localizedCaseInsensitiveContains($0) ? nil : $0 }
        let distance = "\(snapshot.distanceText(miles: journey.miles)) \(snapshot.distanceUnit)"
        let isWide = family == .systemMedium || family == .systemLarge
        let date = isWide ? journey.start.formatted(.dateTime.month().day().year()) : nil
        return [place, distance, date].compactMap { $0 }.joined(separator: " · ")
    }

    private var shuffleButton: some View {
        Button(intent: ShuffleMemoryIntent()) {
            Image(systemName: "shuffle")
                .font(.caption.bold())
                .foregroundStyle(.white)
                .padding(8)
                .background(.black.opacity(0.45), in: .circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Show another memory")
    }
}

private extension JourneyMemory {
    var label: String {
        let year = entry.start.formatted(.dateTime.year())
        return switch kind {
        case .anniversary(let yearsAgo): yearsAgo == 1 ? "1 YEAR AGO" : "\(yearsAgo) YEARS AGO"
        case .sameWeek: "THIS WEEK IN \(year)"
        case .earlier: "FROM \(entry.start.formatted(.dateTime.month(.wide).year()).uppercased())"
        }
    }
}

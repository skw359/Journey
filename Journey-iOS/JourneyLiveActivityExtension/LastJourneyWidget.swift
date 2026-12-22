// The Last Journey widget: the newest route on a map.

import SwiftUI
import WidgetKit

nonisolated struct LastJourneyEntry: TimelineEntry {
    let date: Date
    let snapshot: JourneySnapshot?
    let picture: WidgetPicture?
}

/// One entry: the app reloads this widget when there is a new journey or map.
nonisolated struct LastJourneyProvider: TimelineProvider {
    func placeholder(in context: Context) -> LastJourneyEntry {
        LastJourneyEntry(date: .now, snapshot: .sample, picture: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (LastJourneyEntry) -> Void) {
        completion(entry(in: context))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LastJourneyEntry>) -> Void) {
        completion(Timeline(entries: [entry(in: context)], policy: .never))
    }

    private func entry(in context: Context) -> LastJourneyEntry {
        let snapshot = JourneySnapshot.load(orSampleIf: context.isPreview)
        let picture = snapshot?.latest.flatMap {
            WidgetImages.picture(for: $0, filling: context.displaySize, scale: 3, preferPhoto: false)
        }
        return LastJourneyEntry(date: .now, snapshot: snapshot, picture: picture)
    }
}

struct LastJourneyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: JourneySnapshot.lastJourneyWidgetKind, provider: LastJourneyProvider()) { entry in
            LastJourneyView(entry: entry)
        }
        .configurationDisplayName("Last Journey")
        .description("Your newest route on a map.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

private struct LastJourneyView: View {
    let entry: LastJourneyEntry

    var body: some View {
        if let snapshot = entry.snapshot, let journey = snapshot.latest {
            PictureCard(
                picture: entry.picture,
                label: "LAST JOURNEY",
                title: journey.name,
                detail: snapshot.detailText(journey, date: .dateTime.month().day())
            ) {}
            .widgetURL(JourneySnapshot.url(forJourney: journey.id))
        } else {
            OpenAppNote(text: entry.snapshot == nil ? "Open Journey" : "No journeys yet.")
                .containerBackground(.black, for: .widget)
        }
    }
}

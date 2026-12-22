// A map or photo filling the widget with text over it, for Last Journey and Memories.

import SwiftUI
import WidgetKit

struct PictureCard<Accessory: View>: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetContentMargins) private var margins

    let picture: WidgetPicture?
    let label: String
    let title: String
    let detail: String
    @ViewBuilder let accessory: Accessory

    private var isMap: Bool { picture?.isPhoto == false }

    var body: some View {
        ZStack(alignment: isMap ? .topLeading : .bottomLeading) {
            // In the content, because tinted Home Screens remove a widget's background.
            if let picture {
                Image(uiImage: picture.image)
                    .resizable()
                    .widgetAccentedRenderingMode(.fullColor)
                    .scaledToFill()
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                    .clipped()
                    .privacySensitive()
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(label)
                    .font(.caption2.bold())
                    .foregroundStyle(accent)
                    .widgetAccentable()
                Text(title)
                    .font(family == .systemLarge ? .title2.bold() : .headline)
                    .foregroundStyle(.white)
                    .lineLimit(isMap && family == .systemSmall ? 1 : 2)
                    .privacySensitive()
                Text(detail)
                    .font(family == .systemLarge ? .subheadline : .caption)
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(1)
                    .privacySensitive()
            }
            .minimumScaleFactor(0.8)
            .padding(margins)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isMap ? .topLeading : .bottomLeading)
        .overlay(alignment: isMap ? .bottomTrailing : .topTrailing) { accessory.padding(margins) }
        .containerBackground(for: .widget) { StartJourneyBackground(tint: accent) }
    }
}

extension JourneySnapshot {
    /// "42.6 mi · 1h 24m · Dec 22"
    func detailText(_ entry: Entry, date: Date.FormatStyle) -> String {
        let duration = entry.seconds.flatMap { seconds -> String? in
            guard seconds >= 60 else { return nil }
            return Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
        }
        return ["\(distanceText(miles: entry.miles)) \(distanceUnit)", duration, entry.start.formatted(date)]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

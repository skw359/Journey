// The Heatmap widget: a square for each day of the last few months, brighter for longer days.

import SwiftUI
import WidgetKit

struct HeatmapWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TravelHeatmap", provider: SnapshotProvider()) { entry in
            HeatmapView(entry: entry)
                .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Travel Heatmap")
        .description("The days you've travelled, brighter for longer distances.")
        .supportedFamilies([.systemMedium])
    }
}

private struct HeatmapView: View {
    let entry: SnapshotEntry

    private let gap: CGFloat = 3
    private let headerHeight: CGFloat = 20
    private let monthsHeight: CGFloat = 14

    var body: some View {
        if let snapshot = entry.snapshot {
            GeometryReader { geometry in
                let cell = max((geometry.size.height - headerHeight - monthsHeight - gap * 6) / 7, 1)
                // As many weeks as fit.
                let columns = max(Int((geometry.size.width + gap) / (cell + gap)), 1)
                let columnGap = columns > 1 ? (geometry.size.width - cell * CGFloat(columns)) / CGFloat(columns - 1) : gap
                let map = TravelHeatmap(journeys: snapshot.journeys, weeks: columns, endingOn: entry.date)
                let summary = "\(snapshot.distanceText(miles: map.miles)) \(snapshot.distanceUnit) · "
                    + "\(map.activeDays) \(map.activeDays == 1 ? "day" : "days")"

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("TRAVEL").font(.caption2.bold()).foregroundStyle(accent).widgetAccentable()
                        Spacer()
                        Text(summary).font(.caption2).foregroundStyle(.gray)
                    }
                    .lineLimit(1)
                    .frame(height: headerHeight, alignment: .top)
                    grid(map, cell: cell, columnGap: columnGap)
                    months(map, step: cell + columnGap)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Last \(columns) weeks: \(summary) travelled")
            }
        } else {
            OpenAppNote()
        }
    }

    private func grid(_ map: TravelHeatmap, cell: CGFloat, columnGap: CGFloat) -> some View {
        HStack(spacing: columnGap) {
            ForEach(map.weeks.indices, id: \.self) { week in
                VStack(spacing: gap) {
                    ForEach(0..<7, id: \.self) { weekday in
                        square(map.weeks[week][weekday]).frame(width: cell, height: cell)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func square(_ day: TravelHeatmap.Day?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 3)
        if let day {
            let isToday = Calendar.current.isDate(day.date, inSameDayAs: entry.date)
            shape
                .fill(day.level == 0 ? Color.white.opacity(0.1) : accent.opacity([0.3, 0.5, 0.75, 1][day.level - 1]))
                .overlay { if isToday { shape.strokeBorder(.white.opacity(0.8), lineWidth: 1) } }
        } else {
            Color.clear
        }
    }

    /// Each month's name under the week it starts in.
    private func months(_ map: TravelHeatmap, step: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
            ForEach(map.weeks.indices.dropLast(), id: \.self) { week in
                if let first = map.weeks[week].compactMap({ $0 }).first(where: {
                    Calendar.current.component(.day, from: $0.date) == 1
                }) {
                    Text(first.date.formatted(.dateTime.month(.abbreviated)))
                        .font(.system(size: 9))
                        .foregroundStyle(.gray)
                        .fixedSize()
                        .offset(x: CGFloat(week) * step)
                }
            }
        }
        .frame(height: monthsHeight)
    }
}

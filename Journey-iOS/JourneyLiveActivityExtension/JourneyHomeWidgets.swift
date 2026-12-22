// Home and Lock Screen widgets: This Week, On This Day and Start/Stop Journey.

import AppIntents
import SwiftUI
import WidgetKit

private let accent = Color(red: 0, green: 230 / 255, blue: 118 / 255)
private let stopRed = Color(red: 1, green: 59 / 255, blue: 48 / 255)

nonisolated struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snapshot: JourneySnapshot?
}

/// An entry now and at each of the next midnights, so dates roll over without the app running.
nonisolated struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: JourneySnapshot(useMetric: false, journeys: []))
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: .now, snapshot: JourneySnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        let snapshot = JourneySnapshot.load()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let midnights = (1...7).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        let entries = ([.now] + midnights).map { SnapshotEntry(date: $0, snapshot: snapshot) }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct ThisWeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ThisWeek", provider: SnapshotProvider()) { entry in
            ThisWeekView(entry: entry)
                .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("This Week")
        .description("How far you've travelled this week.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

private struct ThisWeekView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            let week = snapshot.week(containing: entry.date)
            let distance = snapshot.distanceText(miles: week.miles)
            let count = "\(week.count) \(week.count == 1 ? "journey" : "journeys")"
            switch family {
            case .accessoryCircular:
                VStack(spacing: 0) {
                    Text(distance).font(.headline).minimumScaleFactor(0.6).lineLimit(1)
                    Text(snapshot.distanceUnit).font(.caption2)
                }
                .padding(4)
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Text("This Week").font(.caption).widgetAccentable()
                    Text("\(distance) \(snapshot.distanceUnit)").font(.headline)
                    Text(count).font(.caption)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Text("THIS WEEK").font(.caption2.bold()).foregroundStyle(accent)
                    Spacer()
                    Text(distance)
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                    Text("\(snapshot.distanceUnit) · \(count)").font(.caption).foregroundStyle(.gray)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            OpenAppNote()
        }
    }
}

struct OnThisDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "OnThisDay", provider: SnapshotProvider()) { entry in
            OnThisDayView(entry: entry)
                .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("On This Day")
        .description("A journey from this date in an earlier year.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

private struct OnThisDayView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            if let memory = snapshot.onThisDay(entry.date) {
                memoryView(memory.entry, yearsAgo: memory.yearsAgo, snapshot: snapshot)
                    .widgetURL(JourneySnapshot.url(forJourney: memory.entry.id))
            } else {
                Text("No past journeys on this day.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            OpenAppNote()
        }
    }

    private func memoryView(_ journey: JourneySnapshot.Entry, yearsAgo: Int, snapshot: JourneySnapshot) -> some View {
        let isLockScreen = family == .accessoryRectangular
        return VStack(alignment: .leading, spacing: isLockScreen ? 0 : 4) {
            Text(yearsAgo == 1 ? "1 YEAR AGO" : "\(yearsAgo) YEARS AGO")
                .font(.caption2.bold())
                .foregroundStyle(accent)
                .widgetAccentable()
            if !isLockScreen { Spacer() }
            Text(journey.name)
                .font(isLockScreen ? .headline : .title3.bold())
                .lineLimit(isLockScreen ? 1 : 2)
                .privacySensitive()
            Text("\(snapshot.distanceText(miles: journey.miles)) \(snapshot.distanceUnit) · \(journey.start.formatted(.dateTime.year()))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .privacySensitive()
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct OpenAppNote: View {
    var body: some View {
        Text("Open Journey")
            .font(.caption)
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
    }
}

nonisolated struct StartEntry: TimelineEntry {
    let date: Date
    /// Nil when nothing is recording.
    var startedAt: Date?
    var distance: String?

    static func current(at date: Date = .now) -> StartEntry {
        StartEntry(date: date, startedAt: RecordingStatus.startedAt, distance: RecordingStatus.distanceText)
    }
}

/// The app reloads this widget when a recording starts, stops or gets further. The second entry
/// is for the first minute, when the time switches from seconds to minutes.
nonisolated struct StartProvider: TimelineProvider {
    func placeholder(in context: Context) -> StartEntry { StartEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (StartEntry) -> Void) {
        completion(context.isPreview ? StartEntry(date: .now) : .current())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<StartEntry>) -> Void) {
        var entries = [StartEntry.current()]
        // Just past 60 so that rounding can't leave this entry on seconds.
        if let firstMinute = entries[0].startedAt?.addingTimeInterval(60.1), firstMinute > entries[0].date {
            entries.append(.current(at: firstMinute))
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

struct StartJourneyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: RecordingStatus.widgetKind, provider: StartProvider()) { entry in
            StartJourneyView(entry: entry)
                .containerBackground(for: .widget) {
                    StartJourneyBackground(tint: entry.startedAt == nil ? accent : stopRed)
                }
        }
        .configurationDisplayName("Start Journey")
        .description("Start or stop recording with one tap.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

private struct StartJourneyView: View {
    @Environment(\.widgetFamily) private var family
    let entry: StartEntry

    private var isRecording: Bool { entry.startedAt != nil }

    var body: some View {
        Group {
            if isRecording {
                Button(intent: StopJourneyIntent()) { label }
            } else {
                Button(intent: StartJourneyIntent()) { label }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isRecording ? "Stop Journey" : "Start Journey")
    }

    @ViewBuilder
    private var label: some View {
        if family == .accessoryCircular {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: isRecording ? "stop.fill" : "play.fill").font(.title2)
            }
        } else {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 2) {
            // The glyph is cut out of the circle, so it stays visible on tinted Home Screens.
            Image(systemName: isRecording ? "stop.circle.fill" : "play.circle.fill")
                .font(.system(size: isRecording ? 40 : 50))
                .foregroundStyle(isRecording ? stopRed : accent)
                .widgetAccentable()
            Spacer(minLength: 4)
            if let startedAt = entry.startedAt {
                elapsedTime(since: startedAt)
                    .font(.system(.title2, design: .rounded).bold())
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(entry.distance ?? "")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                Text("Stop Journey")
                    .font(.subheadline.bold())
                    .foregroundStyle(stopRed)
            } else {
                Text("Start Journey")
                    .font(.headline)
                    .foregroundStyle(.white)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    /// "42s" in the first minute, then "1m" or "1h 4m". Keeps itself up to date.
    private func elapsedTime(since startedAt: Date) -> Text {
        let isFirstMinute = entry.date.timeIntervalSince(startedAt) < 60
        let units: Set<Duration.UnitsFormatStyle.Unit> = isFirstMinute ? [.seconds] : [.hours, .minutes]
        return Text(
            TimeDataSource<Date>.durationOffset(to: startedAt),
            format: .units(
                allowed: units,
                width: .narrow,
                fractionalPart: .hide(rounded: .down)
            )
        )
    }
}

/// A tinted glow with a dotted route crossing the corner.
private struct StartJourneyBackground: View {
    let tint: Color

    var body: some View {
        LinearGradient(
            colors: [tint.opacity(0.34), tint.opacity(0.05)],
            startPoint: .topTrailing,
            endPoint: .bottomLeading
        )
        .overlay {
            RouteLine().stroke(tint.opacity(0.5), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [0.1, 8]))
        }
        .background(.black)
    }
}

nonisolated private struct RouteLine: Shape {
    func path(in rect: CGRect) -> Path {
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        var path = Path()
        path.move(to: point(0.66, -0.02))
        path.addCurve(to: point(0.76, 0.34), control1: point(0.52, 0.14), control2: point(0.60, 0.28))
        path.addCurve(to: point(1.02, 0.66), control1: point(0.94, 0.41), control2: point(0.80, 0.60))
        return path
    }
}

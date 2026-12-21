// Year in Review: full-screen pages, each animating in the first time it's reached.

import SwiftUI

private enum ReviewPage: Hashable {
    case opener, distance, comparison, earth, bigDay, months, mode, places, photos, finale

    var hue: Double {
        switch self {
        case .opener, .distance, .finale: return 152
        case .comparison: return 205
        case .earth: return 218
        case .bigDay: return 36
        case .months: return 268
        case .mode: return 172
        case .places: return 328
        case .photos: return 20
        }
    }
}

private func accent(_ hue: Double) -> Color {
    Color(hue: hue / 360, saturation: 0.72, brightness: 0.98)
}

struct YearReviewScreen: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(AppConstants.useMetricUnitsKey) private var useMetricUnits = false
    @AppStorage(AppConstants.yearReviewSoundKey) private var soundPreferred = false

    @State private var year: Int?
    @State private var review: YearReview?
    @State private var story: YearReviewStory?
    @State private var errorMessage: String?
    @State private var page: Int? = 0
    @State private var revealed: Set<Int> = []
    @State private var sound = YearReviewSound()
    @State private var soundOn = false

    init(year: Int?) {
        _year = State(initialValue: year)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let review, let story {
                pager(review: review, story: story)
            } else if let review, review.empty {
                emptyState(review)
            } else if let errorMessage {
                VStack(spacing: 14) {
                    Text("Couldn’t load your year")
                        .font(.montserrat(size: 20, weight: .bold))
                    Text(errorMessage)
                        .font(.montserrat(size: 15, weight: .medium))
                        .foregroundStyle(AppConstants.secondaryText)
                        .multilineTextAlignment(.center)
                    Button("Try again") { Task { await load() } }
                        .buttonStyle(.glass)
                }
                .padding(32)
            } else {
                ProgressView()
                    .tint(AppConstants.journeyGreen)
            }
        }
        .overlay(alignment: .top) { controls }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .task(id: year) { await load() }
        .onChange(of: useMetricUnits) { rebuildStory() }
        .onAppear {
            if soundPreferred {
                soundOn = true
                Task { await sound.start() }
            }
        }
        .onDisappear { sound.stop() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                if soundOn { Task { await sound.start() } }
            } else {
                sound.stop()
            }
        }
    }

    private func load() async {
        errorMessage = nil
        do {
            let fetched = try await APIService.shared.fetchYearReview(year: year)
            review = fetched
            rebuildStory()
            revealed = []
            page = 0
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    private func rebuildStory() {
        story = review.flatMap { YearReviewStory(review: $0, useMetric: useMetricUnits) }
    }

    private func pick(_ newYear: Int) {
        guard newYear != review?.year else { return }
        review = nil
        story = nil
        year = newYear
    }

    private func toggleSound() {
        if soundOn {
            soundOn = false
            soundPreferred = false
            sound.stop()
        } else {
            soundOn = true
            soundPreferred = true
            Task { await sound.start() }
        }
    }

    private func pages(review: YearReview, story: YearReviewStory) -> [ReviewPage] {
        var list: [ReviewPage] = [.opener, .distance]
        if story.comparison != nil { list.append(.comparison) }
        if story.earth != nil { list.append(.earth) }
        if story.bigDay != nil { list.append(.bigDay) }
        if story.busiest != nil { list.append(.months) }
        if story.topMode != nil { list.append(.mode) }
        if story.discoveries != nil || !(review.states?.visited.isEmpty ?? true) { list.append(.places) }
        if !(review.photos?.isEmpty ?? true) { list.append(.photos) }
        list.append(.finale)
        return list
    }

    private func pager(review: YearReview, story: YearReviewStory) -> some View {
        let list = pages(review: review, story: story)
        return ScrollView(.vertical) {
            LazyVStack(spacing: 0) {
                ForEach(list.indices, id: \.self) { index in
                    pageView(list[index], review: review, story: story, active: revealed.contains(index))
                        .containerRelativeFrame([.horizontal, .vertical])
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.paging)
        .scrollPosition(id: $page)
        .scrollIndicators(.hidden)
        .ignoresSafeArea()
        .overlay(alignment: .trailing) {
            PageDots(count: list.count, current: page ?? 0)
                .padding(.trailing, 10)
        }
        .onChange(of: page, initial: true) { _, index in
            reveal(index ?? 0, in: list)
        }
        .id(review.year)
    }

    private func reveal(_ index: Int, in list: [ReviewPage]) {
        guard list.indices.contains(index), !revealed.contains(index) else { return }
        revealed.insert(index)
        guard index > 0 else { return }
        sound.play(.whoosh, volume: 0.6)
        switch list[index] {
        case .comparison, .earth, .months, .mode:
            sound.play(.chime, volume: 0.8)
        case .photos:
            let count = min(12, review?.photos?.count ?? 0)
            Task {
                for _ in 0..<count {
                    try? await Task.sleep(for: .milliseconds(75))
                    sound.play(.shutter, volume: 0.7)
                }
            }
        case .finale:
            sound.play(.sparkle)
        default:
            break
        }
    }

    @ViewBuilder
    private func pageView(_ kind: ReviewPage, review: YearReview, story: YearReviewStory, active: Bool) -> some View {
        let tick = { sound.play(.tick, volume: 0.5) }
        let land = { sound.play(.land) }
        switch kind {
        case .opener:
            OpenerPage(story: story, review: review, active: active, soundOn: soundOn, onSound: toggleSound, onPick: pick)
        case .distance:
            DistancePage(story: story, active: active, onTick: tick, onLand: land)
        case .comparison:
            if let comparison = story.comparison { ComparisonPage(comparison: comparison, active: active) }
        case .earth:
            if let earth = story.earth { EarthPage(earth: earth, active: active, onTick: tick, onLand: land) }
        case .bigDay:
            if let day = story.bigDay { BigDayPage(day: day, unit: story.unit, longestJourney: story.longestJourney, active: active, onTick: tick, onLand: land) }
        case .months:
            if let busiest = story.busiest { MonthsPage(busiest: busiest, months: review.months ?? [], active: active) }
        case .mode:
            if let mode = story.topMode { ModePage(mode: mode, review: review, useMetric: story.useMetric, active: active) }
        case .places:
            PlacesPage(discoveries: story.discoveries, review: review, active: active, onTick: tick, onLand: land)
        case .photos:
            PhotosPage(photos: review.photos ?? [], active: active)
        case .finale:
            FinalePage(story: story, review: review, active: active, onPick: pick, onDone: { dismiss() }, onShared: { sound.play(.sparkle) })
        }
    }

    private var controls: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 40)
            }
            .buttonStyle(.glass)
            .accessibilityLabel("Close")

            Spacer()

            if story != nil {
                Button(action: toggleSound) {
                    Image(systemName: soundOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 40, height: 40)
                }
                .buttonStyle(.glass)
                .accessibilityLabel(soundOn ? "Turn sound off" : "Turn sound on")
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private func emptyState(_ review: YearReview) -> some View {
        VStack(spacing: 16) {
            Image(systemName: "calendar.badge.exclamationmark")
                .font(.system(size: 40))
                .foregroundStyle(AppConstants.secondaryText)
            Text(verbatim: "No journeys in \(review.year)")
                .font(.montserrat(size: 22, weight: .bold))
            Text(review.years.isEmpty ? "Record some journeys and your year in review will appear here." : "Pick a year you traveled in:")
                .font(.montserrat(size: 15, weight: .medium))
                .foregroundStyle(AppConstants.secondaryText)
                .multilineTextAlignment(.center)
            YearPills(years: review.years, current: review.year, hue: 152, onPick: pick)
        }
        .padding(32)
    }
}

private struct PageScaffold<Content: View>: View {
    let hue: Double
    var space = false
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            content
        }
        .padding(.horizontal, 28)
        .padding(.top, 100)
        .padding(.bottom, 70)
        .frame(maxWidth: 620, maxHeight: .infinity, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ReviewBackground(hue: hue, space: space))
        .clipped()
    }
}

private struct ReviewBackground: View {
    let hue: Double
    var space = false

    var body: some View {
        ZStack {
            if space {
                Color(red: 0.008, green: 0.016, blue: 0.04)
                RadialGradient(colors: [Color(red: 0.16, green: 0.39, blue: 0.78).opacity(0.3), .clear], center: UnitPoint(x: 0.5, y: 0.62), startRadius: 0, endRadius: 420)
            } else {
                Color(hue: hue / 360, saturation: 0.3, brightness: 0.06)
                RadialGradient(colors: [Color(hue: hue / 360, saturation: 0.9, brightness: 0.55).opacity(0.45), .clear], center: UnitPoint(x: 0.1, y: 0.04), startRadius: 0, endRadius: 520)
                RadialGradient(colors: [Color(hue: (hue + 45).truncatingRemainder(dividingBy: 360) / 360, saturation: 0.9, brightness: 0.55).opacity(0.22), .clear], center: UnitPoint(x: 0.95, y: 1), startRadius: 0, endRadius: 460)
            }
        }
        .ignoresSafeArea()
    }
}

private struct Kicker: View {
    let text: String
    let hue: Double
    let active: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shown = active || reduceMotion
        Text(text.uppercased())
            .font(.montserrat(size: 13, weight: .bold))
            .tracking(shown ? 2 : 8)
            .foregroundStyle(accent(hue))
            .opacity(shown ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 1.2), value: active)
    }
}

private struct Headline: View {
    let text: String
    let active: Bool
    var size: CGFloat = 40
    var delay = 0.15

    var body: some View {
        RevealText(text: text, active: active, delay: delay)
            .font(.montserrat(size: size, weight: .heavy))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct Paragraph: View {
    let text: String
    let active: Bool
    var delay = 0.45

    var body: some View {
        Text(text)
            .font(.montserrat(size: 17, weight: .medium))
            .foregroundStyle(.white.opacity(0.72))
            .fixedSize(horizontal: false, vertical: true)
            .reveal(active, delay: delay)
    }
}

private struct Note: View {
    let text: String
    let active: Bool

    var body: some View {
        Text(text)
            .font(.montserrat(size: 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.5))
            .fixedSize(horizontal: false, vertical: true)
            .reveal(active, delay: 0.7)
    }
}

private struct BigNumber: View {
    let value: Double
    var digits = 0
    let unit: String
    let hue: Double
    let active: Bool
    var size: CGFloat = 88
    var onTick: (() -> Void)?
    var onLand: (() -> Void)?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            RollingNumber(value: value, digits: digits, active: active, onStep: onTick, onLand: onLand)
                .font(.montserrat(size: size, weight: .heavy))
                .foregroundStyle(accent(hue))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            Text(unit)
                .font(.montserrat(size: size * 0.3, weight: .bold))
                .foregroundStyle(.white)
                .reveal(active, delay: 0.3)
        }
    }
}

private struct YearPills: View {
    let years: [YearReview.YearCount]
    let current: Int
    let hue: Double
    let onPick: (Int) -> Void

    var body: some View {
        if !years.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(years.sorted { $0.year < $1.year }, id: \.year) { item in
                        Button {
                            onPick(item.year)
                        } label: {
                            Text(verbatim: String(item.year))
                                .font(.montserrat(size: 14, weight: .bold))
                                .foregroundStyle(item.year == current ? Color.black : Color.white.opacity(0.75))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(item.year == current ? accent(hue) : Color.white.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(item.year == current ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

private struct PageDots: View {
    let count: Int
    let current: Int

    var body: some View {
        VStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(Color.white.opacity(index == current ? 0.95 : 0.3))
                    .frame(width: 4, height: index == current ? 18 : 6)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: current)
        .accessibilityElement()
        .accessibilityLabel("Page \(current + 1) of \(count)")
    }
}

private struct OpenerPage: View {
    let story: YearReviewStory
    let review: YearReview
    let active: Bool
    let soundOn: Bool
    let onSound: () -> Void
    let onPick: (Int) -> Void

    var body: some View {
        PageScaffold(hue: ReviewPage.opener.hue) {
            YearPills(years: review.years, current: review.year, hue: ReviewPage.opener.hue, onPick: onPick)
                .padding(.bottom, 18)
            Kicker(text: "Your year in Journey", hue: ReviewPage.opener.hue, active: active)
            RevealText(text: String(story.year), active: active, delay: 0.1, duration: 1.3)
                .font(.montserrat(size: 132, weight: .heavy))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            if let partial = story.partial {
                Text(partial)
                    .font(.montserrat(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .overlay(Capsule().stroke(Color.white.opacity(0.18)))
                    .reveal(active, delay: 0.5)
            }
            RevealText(
                text: "\(YearReviewFormat.plural(story.journeys, "journey")) across \(YearReviewFormat.plural(story.activeDays, "day")). Here’s how \(String(story.year)) moved.",
                active: active,
                delay: 0.6
            )
            .font(.montserrat(size: 21, weight: .semibold))
            .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 14) {
                Image(systemName: "chevron.compact.down")
                    .font(.system(size: 28, weight: .semibold))
                    .symbolEffect(.pulse)
                    .accessibilityLabel("Swipe up to start")
                if !soundOn {
                    Button(action: onSound) {
                        Label("Play with sound", systemImage: "speaker.wave.2.fill")
                            .font(.montserrat(size: 14, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.glass)
                }
            }
            .padding(.top, 30)
            .reveal(active, delay: 1)
        }
    }
}

private struct DistancePage: View {
    let story: YearReviewStory
    let active: Bool
    let onTick: () -> Void
    let onLand: () -> Void

    var body: some View {
        let hue = ReviewPage.distance.hue
        PageScaffold(hue: hue) {
            Kicker(text: "All told, you covered", hue: hue, active: active)
            BigNumber(value: story.distance, digits: YearReviewFormat.distanceDigits(story.distance), unit: story.unit,
                      hue: hue, active: active, onTick: onTick, onLand: onLand)
            TrailShape()
                .trim(from: 0, to: active ? 1 : 0)
                .stroke(accent(hue), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(height: 70)
                .animation(.easeInOut(duration: 2.2).delay(0.3), value: active)
                .accessibilityHidden(true)
            Paragraph(text: "Over \(YearReviewFormat.plural(story.journeys, "journey"))\(story.movingTimeMs > 0 ? " and \(YearReviewFormat.compactDuration(milliseconds: story.movingTimeMs)) on the move" : "").", active: active)
        }
    }
}

private nonisolated struct TrailShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let w = rect.width
        let h = rect.height
        path.move(to: CGPoint(x: 0, y: h * 0.75))
        path.addCurve(to: CGPoint(x: w * 0.47, y: h * 0.5), control1: CGPoint(x: w * 0.16, y: h * 0.08), control2: CGPoint(x: w * 0.3, y: h * 0.92))
        path.addCurve(to: CGPoint(x: w, y: h * 0.33), control1: CGPoint(x: w * 0.64, y: h * 0.08), control2: CGPoint(x: w * 0.78, y: 0))
        return path
    }
}

private nonisolated struct ArcShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 12, y: rect.maxY - 12))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - 12, y: rect.maxY - 12), control: CGPoint(x: rect.midX, y: rect.minY - rect.height * 0.7))
        return path
    }
}

private struct ComparisonPage: View {
    let comparison: YearReviewStory.Comparison
    let active: Bool

    var body: some View {
        let hue = ReviewPage.comparison.hue
        PageScaffold(hue: hue) {
            Kicker(text: "That’s the distance from", hue: hue, active: active)
            Headline(text: "\(comparison.from) to \(comparison.to)", active: active)
            ZStack {
                ArcShape()
                    .stroke(Color.white.opacity(0.15), style: StrokeStyle(lineWidth: 2, dash: [4, 8]))
                ArcShape()
                    .trim(from: 0, to: active ? 1 : 0)
                    .stroke(accent(hue), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .animation(.easeInOut(duration: 2.2).delay(0.3), value: active)
            }
            .frame(height: 130)
            .overlay(alignment: .bottomLeading) {
                Circle().fill(.white).frame(width: 16, height: 16).padding(4)
            }
            .overlay(alignment: .bottomTrailing) {
                Circle().fill(accent(hue)).frame(width: 16, height: 16).padding(4)
                    .scaleEffect(active ? 1 : 0.01)
                    .animation(.spring(duration: 0.5, bounce: 0.5).delay(2.3), value: active)
            }
            .padding(.vertical, 12)
            .accessibilityHidden(true)
            if let times = comparison.times {
                Text("…\(times).")
                    .font(.montserrat(size: 28, weight: .bold))
                    .reveal(active, delay: 2.2)
            }
            Note(text: comparison.note, active: active)
        }
    }
}

private struct EarthPage: View {
    let earth: YearReviewStory.Earth
    let active: Bool
    let onTick: () -> Void
    let onLand: () -> Void

    var body: some View {
        let hue = ReviewPage.earth.hue
        PageScaffold(hue: hue, space: true) {
            Kicker(text: "Seen from space", hue: hue, active: active)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                RollingNumber(value: earth.figure, digits: earth.figureDigits, active: active, onStep: onTick, onLand: onLand)
                if earth.isPercent { Text(verbatim: "%") }
            }
            .font(.montserrat(size: 54, weight: .heavy))
            .foregroundStyle(accent(hue))
            Headline(text: earth.phrase, active: active, size: 32, delay: 0.4)
            YearReviewGlobe(laps: earth.laps, active: active)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, -12)
                .opacity(active ? 1 : 0)
                .scaleEffect(active ? 1 : 0.9)
                .animation(.easeOut(duration: 1.4).delay(0.15), value: active)
            Paragraph(text: earth.moon, active: active, delay: 0.9)
            Note(text: earth.note, active: active)
        }
    }
}

private struct BigDayPage: View {
    let day: YearReviewStory.BigDay
    let unit: String
    let longestJourney: String?
    let active: Bool
    let onTick: () -> Void
    let onLand: () -> Void

    var body: some View {
        let hue = ReviewPage.bigDay.hue
        PageScaffold(hue: hue) {
            VStack(spacing: 0) {
                Text(YearReviewFormat.monthShort(day.date).uppercased())
                    .font(.montserrat(size: 15, weight: .heavy))
                    .tracking(2)
                    .foregroundStyle(Color(red: 0.1, green: 0.07, blue: 0.02))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(accent(hue))
                Text(verbatim: String(Int(day.date.split(separator: "-").last ?? "") ?? 0))
                    .font(.montserrat(size: 64, weight: .heavy))
                    .padding(.vertical, 6)
            }
            .frame(width: 130)
            .background(Color.white.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.12)))
            .rotationEffect(.degrees(active ? -4 : -14))
            .reveal(active)
            .animation(.spring(duration: 0.9, bounce: 0.35), value: active)
            .accessibilityHidden(true)
            .padding(.bottom, 12)

            Kicker(text: "Your biggest day", hue: hue, active: active)
            Headline(text: day.headline, active: active, size: 34)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                RollingNumber(value: day.value, digits: YearReviewFormat.distanceDigits(day.value), active: active, onStep: onTick, onLand: onLand)
                Text("\(unit) in one day")
            }
            .font(.montserrat(size: 28, weight: .bold))
            .foregroundStyle(accent(hue))
            Paragraph(text: [day.journeys > 1 ? "Spread over \(day.journeys) journeys." : "All in a single journey.", longestJourney].compactMap { $0 }.joined(separator: " "), active: active)
        }
    }
}

private struct MonthsPage: View {
    let busiest: YearReviewStory.BusiestMonth
    let months: [YearReview.Month]
    let active: Bool

    var body: some View {
        let hue = ReviewPage.months.hue
        let peak = max(months.map(\.distanceMiles).max() ?? 0, 0)
        PageScaffold(hue: hue) {
            Kicker(text: "Your biggest month", hue: hue, active: active)
            Headline(text: busiest.name, active: active, size: 52)
            Paragraph(text: "\(busiest.distance) across \(YearReviewFormat.plural(busiest.journeys, "journey")) on \(YearReviewFormat.plural(busiest.activeDays, "day"))\(busiest.share >= 0.05 ? " — \(Int((busiest.share * 100).rounded()))% of your year’s distance" : "").", active: active)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(months.enumerated()), id: \.element.id) { index, month in
                    let isPeak = month.month == busiest.month
                    VStack(spacing: 8) {
                        Group {
                            if month.future == true {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            } else {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(isPeak ? accent(hue) : Color.white.opacity(0.14))
                                    .shadow(color: isPeak ? accent(hue).opacity(0.6) : .clear, radius: 14)
                            }
                        }
                        .frame(height: peak > 0 ? max(6, 190 * month.distanceMiles / peak) : 6)
                        .frame(height: 190, alignment: .bottom)
                        .scaleEffect(x: 1, y: active ? 1 : 0.02, anchor: .bottom)
                        .animation(.spring(duration: 0.9, bounce: 0.2).delay(0.3 + Double(index) * 0.05), value: active)
                        Text(YearReviewFormat.monthLetter(month.month))
                            .font(.montserrat(size: 12, weight: .bold))
                            .foregroundStyle(isPeak ? accent(hue) : Color.white.opacity(0.6))
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement()
                    .accessibilityLabel("\(YearReviewFormat.monthName(month.month)): \(month.future == true ? "still to come" : "\(month.journeys) journeys")")
                }
            }
            .padding(.top, 18)
            Note(text: "Busiest is measured by distance traveled.", active: active)
        }
        .overlay(alignment: .topTrailing) {
            Text(busiest.name)
                .font(.montserrat(size: 150, weight: .heavy))
                .foregroundStyle(.white.opacity(0.05))
                .lineLimit(1)
                .fixedSize()
                .offset(x: active ? 40 : 120, y: 60)
                .opacity(active ? 1 : 0)
                .animation(.easeOut(duration: 1.6), value: active)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .clipped()
    }
}

private struct ModePage: View {
    let mode: YearReviewStory.TopMode
    let review: YearReview
    let useMetric: Bool
    let active: Bool

    var body: some View {
        let hue = ReviewPage.mode.hue
        let modes = review.modes ?? []
        let total = modes.reduce(0.0) { $0 + $1.distanceMiles }
        PageScaffold(hue: hue) {
            Image(systemName: YearReviewStory.modeSymbol(mode.mode))
                .font(.system(size: 48, weight: .semibold))
                .foregroundStyle(accent(hue))
                .frame(width: 110, height: 110)
                .background(accent(hue).opacity(0.14), in: Circle())
                .overlay(Circle().stroke(accent(hue), lineWidth: 2))
                .symbolEffect(.bounce, value: active)
                .reveal(active)
                .padding(.bottom, 8)
            Kicker(text: "How you got around", hue: hue, active: active)
            Headline(text: mode.headline, active: active)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                RollingNumber(value: (mode.share * 100).rounded(), active: active)
                    .foregroundStyle(.white)
                Text(verbatim: "% of your distance, over \(YearReviewFormat.plural(mode.journeys, "journey")).")
            }
            .font(.montserrat(size: 17, weight: .medium))
            .foregroundStyle(.white.opacity(0.72))
            if modes.count > 1 {
                VStack(spacing: 12) {
                    ForEach(Array(modes.enumerated()), id: \.element.id) { index, item in
                        let share = total > 0 ? item.distanceMiles / total : 0
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(YearReviewStory.modePhrase(item.mode).short)
                                    .font(.montserrat(size: 14, weight: .semibold))
                                Spacer()
                                Text(DistanceFormatter.format(item.distanceMiles, useMetric: useMetric) + " " + DistanceFormatter.unit(useMetric: useMetric))
                                    .font(.montserrat(size: 13, weight: .medium))
                                    .foregroundStyle(.white.opacity(0.6))
                                    .monospacedDigit()
                            }
                            GeometryReader { geometry in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.12))
                                    Capsule().fill(accent(hue))
                                        .frame(width: max(4, geometry.size.width * (active ? share : 0)))
                                        .animation(.spring(duration: 1, bounce: 0.1).delay(0.4 + Double(index) * 0.09), value: active)
                                }
                            }
                            .frame(height: 10)
                        }
                    }
                }
                .padding(.top, 18)
            }
            if let unknown = review.unknownModeJourneys, unknown > 0 {
                Note(text: "\(YearReviewFormat.plural(unknown, "journey")) had no travel mode recorded and \(unknown == 1 ? "is" : "are") counted as driving, as in Fun Stats.", active: active)
            }
        }
    }
}

private struct PlacesPage: View {
    let discoveries: YearReviewStory.Discoveries?
    let review: YearReview
    let active: Bool
    let onTick: () -> Void
    let onLand: () -> Void

    var body: some View {
        let hue = ReviewPage.places.hue
        PageScaffold(hue: hue) {
            if let discoveries {
                Kicker(text: discoveries.kicker, hue: hue, active: active)
                BigNumber(value: Double(discoveries.count), unit: discoveries.label, hue: hue, active: active, size: 80, onTick: onTick, onLand: onLand)
                Paragraph(text: discoveries.sub, active: active)
                let shown = Array(discoveries.names.prefix(18))
                let hidden = discoveries.names.count - shown.count + discoveries.more
                if !shown.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { index, name in
                            Text(name)
                                .font(.montserrat(size: 14, weight: .semibold))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Color.white.opacity(0.08), in: Capsule())
                                .overlay(Capsule().stroke(Color.white.opacity(0.12)))
                                .reveal(active, delay: 0.5 + Double(index) * 0.04, distance: 10)
                        }
                        if hidden > 0 {
                            Text("and \(YearReviewFormat.number(Double(hidden))) more")
                                .font(.montserrat(size: 14, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.6))
                                .padding(.vertical, 7)
                                .reveal(active, delay: 0.5 + Double(shown.count) * 0.04, distance: 10)
                        }
                    }
                    .padding(.top, 6)
                }
                ForEach(discoveries.caveats, id: \.self) { caveat in
                    Note(text: caveat, active: active)
                }
            }
            if let states = review.states, !states.visited.isEmpty {
                let fresh = (review.hasHistoryBefore ?? false) ? states.newStates.count : 0
                Paragraph(text: "\(YearReviewFormat.plural(states.visited.count, "US state")) visited\(fresh > 0 ? ", \(fresh) of them new this year" : "").", active: active, delay: 0.9)
                    .padding(.top, 10)
            }
        }
    }
}

private struct PhotosPage: View {
    let photos: [YearReview.Photo]
    let active: Bool

    @State private var failed: Set<String> = []

    var body: some View {
        let hue = ReviewPage.photos.hue
        let visible = photos.filter { !failed.contains($0.filename) }
        PageScaffold(hue: hue) {
            Kicker(text: "The year in pictures", hue: hue, active: active)
            Headline(text: visible.count == 1 ? "One month, one frame" : "\(visible.count) months, \(visible.count) frames", active: active, size: 32)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, photo in
                    JourneyPhotoView(filename: photo.filename, maxPixelSize: 600, thumbnail: true) {
                        _ = failed.insert(photo.filename)
                    }
                    .aspectRatio(0.8, contentMode: .fit)
                    .background(Color.white.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        Text(YearReviewFormat.monthShort(photo.month))
                            .font(.montserrat(size: 11, weight: .bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.black.opacity(0.55), in: Capsule())
                            .padding(6)
                    }
                    .rotationEffect(.degrees(active ? 0 : Double(index % 3 - 1) * 4))
                    .reveal(active, delay: 0.3 + Double(index) * 0.075, distance: 20)
                    .accessibilityElement()
                    .accessibilityLabel("A photo from \(YearReviewFormat.monthName(photo.month))")
                }
            }
            .padding(.top, 8)
            Note(text: "From each month’s longest journey with photos.", active: active)
        }
    }
}

private struct FinalePage: View {
    let story: YearReviewStory
    let review: YearReview
    let active: Bool
    let onPick: (Int) -> Void
    let onDone: () -> Void
    let onShared: () -> Void

    @State private var includePhotos = true
    @State private var shareImage: UIImage?

    private struct Cell: Identifiable {
        let label: String
        let number: Double?
        var digits = 0
        var suffix = ""
        var text = ""
        var id: String { label }
    }

    private var cells: [Cell] {
        var list = [
            Cell(label: "Traveled", number: story.distance, digits: YearReviewFormat.distanceDigits(story.distance), suffix: " \(story.unit)"),
            Cell(label: story.journeys == 1 ? "Journey" : "Journeys", number: Double(story.journeys)),
            Cell(label: "Days on the move", number: Double(story.activeDays)),
        ]
        if let found = story.discoveries { list.append(Cell(label: found.label.capitalized, number: Double(found.count))) }
        if let mode = story.topMode { list.append(Cell(label: "Top mode", number: nil, text: mode.short)) }
        if let streak = review.streak { list.append(Cell(label: "Longest streak", number: Double(streak.days), suffix: streak.days == 1 ? " day" : " days")) }
        return list
    }

    var body: some View {
        let hue = ReviewPage.finale.hue
        let hasPhotos = !(review.photos?.isEmpty ?? true)
        PageScaffold(hue: hue) {
            Kicker(text: "That was \(String(story.year))", hue: hue, active: active)
            Headline(text: story.partial != nil ? "And the year isn’t over yet." : "What a year.", active: active, size: 36)
            if let spirit = review.spiritAnimal {
                Paragraph(text: "You traveled like a \(spirit.name). \(spirit.trait).", active: active, delay: 0.4)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Array(cells.enumerated()), id: \.element.id) { index, cell in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(cell.label.uppercased())
                            .font(.montserrat(size: 10, weight: .bold))
                            .tracking(1)
                            .foregroundStyle(.white.opacity(0.6))
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            if let number = cell.number {
                                RollingNumber(value: number, digits: cell.digits, active: active, steps: 6, haptics: false)
                                Text(cell.suffix)
                            } else {
                                Text(cell.text)
                            }
                        }
                        .font(.montserrat(size: 22, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .reveal(active, delay: 0.5 + Double(index) * 0.06, distance: 14)
                }
            }
            .padding(.top, 8)

            HStack(spacing: 10) {
                if let shareImage {
                    ShareLink(
                        item: Image(uiImage: shareImage),
                        preview: SharePreview("My \(String(story.year)) in Journey", image: Image(uiImage: shareImage))
                    ) {
                        Label("Share image", systemImage: "square.and.arrow.up")
                            .font(.montserrat(size: 15, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(accent(hue))
                    .simultaneousGesture(TapGesture().onEnded { onShared() })
                } else {
                    ProgressView()
                        .tint(.white)
                    Text("Creating your image…")
                        .font(.montserrat(size: 14, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            .padding(.top, 14)
            .reveal(active, delay: 0.9)

            if hasPhotos {
                Toggle("Include photos", isOn: $includePhotos)
                    .font(.montserrat(size: 14, weight: .semibold))
                    .tint(accent(hue))
                    .frame(maxWidth: 260)
                    .reveal(active, delay: 1)
            }
            Note(text: "The image shows totals\(includePhotos && hasPhotos ? " and your monthly photos" : "") only: no maps, places or journey names.", active: active)

            YearPills(years: review.years, current: review.year, hue: hue, onPick: onPick)
                .padding(.top, 10)
                .reveal(active, delay: 1.1)
            Button("Done", action: onDone)
                .font(.montserrat(size: 15, weight: .semibold))
                .buttonStyle(.glass)
                .padding(.top, 6)
                .reveal(active, delay: 1.2)
        }
        .task(id: RenderKey(active: active, includePhotos: includePhotos, unit: story.unit)) {
            guard active else { return }
            shareImage = nil
            shareImage = await YearReviewShareCard.render(story: story, review: review, includePhotos: includePhotos)
        }
    }

    private struct RenderKey: Equatable {
        let active: Bool
        let includePhotos: Bool
        let unit: String
    }
}

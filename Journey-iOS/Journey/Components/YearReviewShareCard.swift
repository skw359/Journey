// The Year in Review share image: totals and photos only, no maps, places or journey names.

import SwiftUI

struct YearReviewShareCard: View {
    let story: YearReviewStory
    let review: YearReview
    let photos: [(month: String, image: UIImage)]

    static let size = CGSize(width: 1080, height: 1920)
    private static let pad: CGFloat = 84
    private let green = AppConstants.journeyGreen
    private let muted = Color.white.opacity(0.62)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Text("MY YEAR IN REVIEW")
                .font(.montserrat(size: 40, weight: .bold))
                .foregroundStyle(green)
                .padding(.top, 70)
            Text(verbatim: String(story.year))
                .font(.montserrat(size: 250, weight: .heavy))
                .foregroundStyle(.white)
                .padding(.leading, -8)
                .padding(.top, -24)
            hero
            stats.padding(.top, 54)
            months.padding(.top, 60)
            if !photos.isEmpty {
                photoRow.padding(.top, 40)
            }
            Spacer(minLength: 0)
            footer
        }
        .padding(.horizontal, Self.pad)
        .padding(.top, 92)
        .padding(.bottom, 70)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(background)
        .environment(\.colorScheme, .dark)
    }

    private var background: some View {
        ZStack {
            Color(red: 0.016, green: 0.031, blue: 0.024)
            RadialGradient(colors: [Color(red: 0.01, green: 0.85, blue: 0.5).opacity(0.34), .clear], center: UnitPoint(x: 0.13, y: 0.06), startRadius: 0, endRadius: 900)
            RadialGradient(colors: [Color(red: 0, green: 0.55, blue: 1).opacity(0.16), .clear], center: UnitPoint(x: 0.93, y: 0.78), startRadius: 0, endRadius: 820)
        }
    }

    private var header: some View {
        HStack(spacing: 18) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(height: 46)
            Text("Journey")
                .font(.montserrat(size: 34, weight: .bold))
                .foregroundStyle(.white)
            Spacer()
            if let partial = story.partial {
                Text(partial)
                    .font(.montserrat(size: 26, weight: .semibold))
                    .foregroundStyle(muted)
            }
        }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: YearReviewFormat.number(story.distance, digits: YearReviewFormat.distanceDigits(story.distance)))
                .font(.montserrat(size: 180, weight: .heavy))
                .foregroundStyle(green)
                .lineLimit(1)
                .minimumScaleFactor(0.4)
            Text("\(story.unit == "km" ? "kilometers" : "miles") traveled")
                .font(.montserrat(size: 44, weight: .semibold))
                .foregroundStyle(.white)
            if let line = comparisonLine {
                Text(line)
                    .font(.montserrat(size: 34, weight: .medium))
                    .foregroundStyle(muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, 10)
            }
        }
    }

    private var comparisonLine: String? {
        if let comparison = story.comparison {
            return "That’s \(comparison.from) → \(comparison.to)\(comparison.times.map { ", \($0)" } ?? "")"
        }
        if let earth = story.earth, earth.laps >= 1 {
            return "\(YearReviewFormat.number(earth.laps, digits: 1))× around the Earth at the equator"
        }
        return nil
    }

    // Never spend a slot on a zero.
    private var stats: some View {
        var extras: [(String, String)] = []
        if let found = story.discoveries, found.count > 0 {
            extras.append((YearReviewFormat.number(Double(found.count)), found.label))
        }
        if let mode = story.topMode {
            extras.append((mode.short, "\(Int((mode.share * 100).rounded()))% of the distance"))
        }
        if let day = story.bigDay {
            extras.append(("\(YearReviewFormat.number(day.value, digits: YearReviewFormat.distanceDigits(day.value))) \(story.unit)", "longest day"))
        }
        let cells = [
            (YearReviewFormat.number(Double(story.journeys)), story.journeys == 1 ? "journey" : "journeys"),
            (YearReviewFormat.number(Double(story.activeDays)), story.activeDays == 1 ? "day on the move" : "days on the move"),
        ] + extras.prefix(2)
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 24), GridItem(.flexible(), spacing: 24)], spacing: 24) {
            ForEach(cells.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 10) {
                    Text(cells[index].0)
                        .font(.montserrat(size: 68, weight: .heavy))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(cells[index].1)
                        .font(.montserrat(size: 26, weight: .semibold))
                        .foregroundStyle(muted)
                }
                .padding(.horizontal, 32)
                .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            }
        }
    }

    private var months: some View {
        let list = review.months ?? []
        let peak = max(list.map(\.distanceMiles).max() ?? 0, 0)
        let height: CGFloat = photos.isEmpty ? 200 : 100
        return VStack(alignment: .leading, spacing: 30) {
            Text(story.busiest.map { "Biggest month · \($0.name) · \($0.distance)" } ?? "Month by month")
                .font(.montserrat(size: 28, weight: .semibold))
                .foregroundStyle(muted)
            HStack(alignment: .bottom, spacing: 14) {
                ForEach(list) { month in
                    let isPeak = month.month == story.busiest?.month
                    VStack(spacing: 14) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(month.future == true ? Color.white.opacity(0.05) : isPeak ? green : Color.white.opacity(0.14))
                            .frame(height: peak > 0 ? max(6, height * month.distanceMiles / peak) : 6)
                            .frame(height: height, alignment: .bottom)
                        Text(YearReviewFormat.monthLetter(month.month))
                            .font(.montserrat(size: 22, weight: isPeak ? .bold : .semibold))
                            .foregroundStyle(isPeak ? .white : muted)
                    }
                }
            }
        }
    }

    private var photoRow: some View {
        HStack(spacing: 18) {
            ForEach(photos.indices, id: \.self) { index in
                Color.clear
                    .frame(width: 214, height: 236)
                    .overlay {
                        Image(uiImage: photos[index].image)
                            .resizable()
                            .scaledToFill()
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        Text(YearReviewFormat.monthShort(photos[index].month).uppercased())
                            .font(.montserrat(size: 22, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.55), in: Capsule())
                            .padding(14)
                    }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let day = story.bigDay {
                Text("Longest day · \(YearReviewFormat.dayLabel(day.date)) · \(YearReviewFormat.number(day.value, digits: YearReviewFormat.distanceDigits(day.value))) \(story.unit)")
            }
            if let streak = review.streak {
                Text("Longest streak · \(YearReviewFormat.plural(streak.days, "day")) in a row")
            }
        }
        .font(.montserrat(size: 28, weight: .semibold))
        .foregroundStyle(muted)
    }

    // Spread across the year.
    static func exportPicks(_ photos: [YearReview.Photo]) -> [YearReview.Photo] {
        guard photos.count > 4 else { return photos }
        return (0..<4).map { photos[Int((Double($0) * Double(photos.count - 1) / 3).rounded())] }
    }

    // Photos load first: ImageRenderer can't wait for them.
    static func render(story: YearReviewStory, review: YearReview, includePhotos: Bool) async -> UIImage? {
        var loaded: [(month: String, image: UIImage)] = []
        if includePhotos {
            for photo in exportPicks(review.photos ?? []) {
                if let image = await JourneyPhotoCache.shared.image(for: photo.filename, maxPixelSize: 700, thumbnail: true) {
                    loaded.append((photo.month, image))
                }
            }
        }
        let renderer = ImageRenderer(content: YearReviewShareCard(story: story, review: review, photos: loaded))
        renderer.scale = 1
        return renderer.uiImage
    }
}

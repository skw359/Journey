// The cards on the car's screen while recording: the watch app's stats and compass, drawn large.
// CarPlay only gives navigation apps a blank canvas, so each card is a picture in a list row.

import CarPlay
import SwiftUI

/// What the cards show.
struct CarPlayLiveStats: Equatable {
    struct Stat: Equatable {
        let value: String
        let unit: String
    }

    let distance: Stat
    let speed: Stat
    let time: Stat
    /// Degrees clockwise from north, or nil when the car isn't moving.
    let heading: Int?
    /// Shown with the Stop button.
    let caption: String

    init(
        miles: Double, mph: Double, seconds: Int, location: CLLocation?, place: String, isWaitingForGPS: Bool,
        useMetric: Bool
    ) {
        let distance = JourneyUnits.distance(fromMiles: miles, useMetric: useMetric)
        self.distance = Stat(
            value: distance.formatted(.number.precision(.fractionLength(distance < 100 ? 1 : 0))),
            unit: useMetric ? "KM" : "MILES"
        )
        speed = Stat(
            value: "\(Int(JourneyUnits.speed(fromMph: mph, useMetric: useMetric).rounded()))",
            unit: useMetric ? "KM/H" : "MPH"
        )
        time = Stat(value: DurationFormatter.format(seconds), unit: "TIME")
        // To the nearest 5 degrees, so GPS noise doesn't redraw it every second.
        heading = location?.travelHeading.map { Int(($0 / 5).rounded()) * 5 % 360 }
        caption = isWaitingForGPS ? "Waiting for GPS" : (place.isEmpty ? "Recording" : place)
    }
}

extension CLLocation {
    /// The direction of travel. GPS only knows it while moving.
    var travelHeading: CLLocationDirection? { course >= 0 && speed > 1 ? course : nil }
}

/// The list row that holds the cards. Each card is redrawn only when what it shows changes.
final class CarPlayLiveCards {
    let row: CPListImageRowItem
    private let elements: [CPListImageRowItemCardElement]
    private let scale: CGFloat
    private var stats: CarPlayLiveStats

    private static var size: CGSize { CPListImageRowItemCardElement.maximumFullHeightImageSize }

    init(_ stats: CarPlayLiveStats, scale: CGFloat) {
        self.stats = stats
        self.scale = max(scale, 1)
        let scale = self.scale
        elements = Self.cards(for: stats).map { card in
            let element = CPListImageRowItemCardElement(
                image: Self.draw(card, scale: scale), showsImageFullHeight: true, title: nil, subtitle: nil,
                tintColor: nil
            )
            element.accessibilityLabel = card.spoken
            return element
        }
        row = CPListImageRowItem(text: nil, cardElements: elements, allowsMultipleLines: false)
    }

    func update(_ new: CarPlayLiveStats) {
        for (element, (old, card)) in zip(elements, zip(Self.cards(for: stats), Self.cards(for: new))) where old != card {
            element.image = Self.draw(card, scale: scale)
            element.accessibilityLabel = card.spoken
        }
        stats = new
    }

    /// Drawn as a picture, because CarPlay recolors symbols.
    static var stopIcon: UIImage {
        let size = CPListItem.maximumImageSize
        let icon = Image(systemName: "stop.circle.fill")
            .resizable()
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, AppConstants.redAction)
            .padding(4)
            .frame(width: size.width, height: size.height)
        let renderer = ImageRenderer(content: icon)
        renderer.scale = 3
        return (renderer.uiImage ?? UIImage()).withRenderingMode(.alwaysOriginal)
    }

    private static func cards(for stats: CarPlayLiveStats) -> [CarPlayCard] {
        [.stat(stats.distance), .stat(stats.speed), .stat(stats.time), .compass(stats.heading)]
    }

    private static func draw(_ card: CarPlayCard, scale: CGFloat) -> UIImage {
        let renderer = ImageRenderer(content: CarPlayCardView(card: card).frame(width: size.width, height: size.height))
        renderer.scale = scale
        return renderer.uiImage ?? UIImage()
    }
}

enum CarPlayCard: Equatable {
    case stat(CarPlayLiveStats.Stat)
    case compass(Int?)

    static func directionName(_ heading: Int) -> String {
        ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][Int((Double(heading) / 45).rounded()) % 8]
    }

    var spoken: String {
        switch self {
        case .stat(let stat): "\(stat.value) \(stat.unit.lowercased())"
        case .compass(let heading): heading.map { "Heading \(Self.directionName($0))" } ?? "No heading"
        }
    }
}

struct CarPlayCardView: View {
    let card: CarPlayCard

    var body: some View {
        Group {
            switch card {
            case .stat(let stat): label(stat.value, unit: stat.unit)
            case .compass(let heading): compass(heading)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        .environment(\.dynamicTypeSize, .large)
    }

    private func label(_ value: String, unit: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 84, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(.white)
                .minimumScaleFactor(0.3)
                // A fixed height keeps the units level when a long value shrinks.
                .frame(height: 100)
            Text(unit)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(AppConstants.journeyGreen)
        }
        .lineLimit(1)
    }

    /// The dial turns so the direction of travel is at the top, like the watch's compass.
    private func compass(_ heading: Int?) -> some View {
        VStack(spacing: 10) {
            ZStack {
                ForEach(0..<24) { tick in
                    Capsule()
                        .fill(tick % 6 == 0 ? .white : .gray)
                        .frame(width: 3, height: tick % 6 == 0 ? 12 : 7)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .rotationEffect(.degrees(Double(tick) * 15 - Double(heading ?? 0)))
                }
                Image(systemName: "location.north.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(heading == nil ? .gray : AppConstants.journeyGreen)
            }
            .frame(width: 132, height: 132)
            Text(heading.map { CarPlayCard.directionName($0) } ?? "—")
                .font(.system(size: 36, weight: .bold))
                .foregroundStyle(.white)
        }
    }
}

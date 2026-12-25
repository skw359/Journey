// The car's screens while recording: the watch's stats, map and compass pages, drawn large.
// The round buttons are CarPlay's own, so they work by touch and with a knob. Swiping works too.

import CarPlay
import SwiftUI

enum CarPlayRecordingPage: Int, CaseIterable {
    case stats, map, compass

    /// The page beside this one, or nil past either end.
    func neighbor(_ offset: Int) -> Self? { Self(rawValue: rawValue + offset) }

    var title: String {
        switch self {
        case .stats: "Recording"
        case .map: "Map"
        case .compass: "Compass"
        }
    }
}

/// What the pages show. The screen fills it in once a second.
@Observable
final class CarPlayRecordingModel {
    fileprivate(set) var page = CarPlayRecordingPage.stats
    fileprivate(set) var showsWholeRoute = false
    fileprivate(set) var stats: CarPlayLiveStats
    fileprivate(set) var signalFader = CarPlaySignalFader()
    fileprivate(set) var route: [CLLocationCoordinate2D] = []
    fileprivate(set) var position: CLLocationCoordinate2D?
    /// The direction of travel, because the iPhone may lie any way in a car. It keeps the last one
    /// while the car is stopped, and is nil until the car has moved.
    fileprivate(set) var heading: Double?

    fileprivate init(stats: CarPlayLiveStats) { self.stats = stats }
}

final class CarPlayRecordingScreen: NSObject, CPMapTemplateDelegate {
    private static let shortestSwipe: CGFloat = 40

    let canvas: CarPlayCanvas
    private let model: CarPlayRecordingModel
    private let locationService: LocationService
    private var pageButtons: [CarPlayRecordingPage: CPMapButton] = [:]
    private var swipe = CGPoint.zero

    init(window: CPWindow, locationService: LocationService, stop: @escaping () -> Void, showDrives: @escaping () -> Void) {
        self.locationService = locationService
        model = CarPlayRecordingModel(stats: CarPlayLiveStats(live: locationService))
        canvas = CarPlayCanvas(window: window, content: CarPlayRecordingView(model: model))
        super.init()
        update()
        for page in CarPlayRecordingPage.allCases {
            pageButtons[page] = CPMapButton { [weak self] _ in self?.pressed(page) }
        }
        let stopButton = CPMapButton { _ in stop() }
        stopButton.image = CarPlayRoundIcon.image("stop.fill", tint: CarPlayTheme.stop, background: CarPlayTheme.stopButton)
        stopButton.focusedImage = CarPlayRoundIcon.focused("stop.fill")
        updateIcons()

        let template = canvas.template
        template.mapDelegate = self
        template.hidesButtonsWithNavigationBar = false
        template.mapButtons = CarPlayRecordingPage.allCases.compactMap { pageButtons[$0] } + [stopButton]
        // In the bar, so it shows only for a few seconds after a tap.
        let drives = CPBarButton(image: UIImage(systemName: "list.bullet") ?? UIImage()) { _ in showDrives() }
        template.trailingNavigationBarButtons = [drives]
    }

    /// Shows the latest values.
    func update() {
        model.stats = CarPlayLiveStats(live: locationService)
        model.signalFader.update(signal: model.stats.signal, now: ProcessInfo.processInfo.systemUptime)
        model.route = locationService.routeCoordinates
        model.position = model.route.last ?? locationService.latestLocation?.coordinate
        if let heading = locationService.latestLocation?.travelHeading { model.heading = heading }
        canvas.redraw()
    }

    /// Pressing the map's button again switches between following the car and the whole route.
    private func pressed(_ page: CarPlayRecordingPage) {
        if page == .map, model.page == .map {
            model.showsWholeRoute.toggle()
            updateIcons()
            canvas.redraw()
        } else {
            show(page)
        }
    }

    private func show(_ page: CarPlayRecordingPage) {
        guard page != model.page else { return }
        model.page = page
        model.showsWholeRoute = false
        updateIcons()
        update()
    }

    private func updateIcons() {
        for (page, button) in pageButtons {
            let isSelected = page == model.page
            let symbol = symbol(for: page)
            button.image = CarPlayRoundIcon.image(
                symbol, tint: isSelected ? CarPlayTheme.accent : .white,
                background: isSelected ? CarPlayTheme.primaryButton : CarPlayTheme.roundButton
            )
            button.focusedImage = CarPlayRoundIcon.focused(symbol)
        }
    }

    private func symbol(for page: CarPlayRecordingPage) -> String {
        switch page {
        case .stats: "speedometer"
        case .map where model.page == .map && !model.showsWholeRoute: "point.topleft.down.to.point.bottomright.curvepath"
        case .map where model.page == .map: "location.fill"
        case .map: "map.fill"
        case .compass: "location.north.fill"
        }
    }

    // MARK: - Swiping

    func mapTemplateDidBeginPanGesture(_ mapTemplate: CPMapTemplate) {
        swipe = .zero
    }

    func mapTemplate(
        _ mapTemplate: CPMapTemplate, didUpdatePanGestureWithTranslation translation: CGPoint, velocity: CGPoint
    ) {
        swipe = translation
    }

    func mapTemplate(_ mapTemplate: CPMapTemplate, didEndPanGestureWithVelocity velocity: CGPoint) {
        guard abs(swipe.x) > Self.shortestSwipe, abs(swipe.x) > abs(swipe.y) else { return }
        if let page = model.page.neighbor(swipe.x < 0 ? 1 : -1) { show(page) }
    }
}

private extension CarPlayLiveStats {
    init(live locationService: LocationService) {
        self.init(
            miles: locationService.distanceMiles,
            mph: locationService.currentSpeedMph,
            seconds: locationService.elapsedSeconds,
            location: locationService.latestLocation,
            place: GeocodingService.shared.placeLabel,
            isWaitingForGPS: locationService.routeCoordinates.isEmpty,
            useMetric: UserDefaults.standard.bool(forKey: AppConstants.useMetricUnitsKey)
        )
    }
}

/// Icons for CarPlay's round map buttons. The disc is part of the picture, to get the watch's colors.
private enum CarPlayRoundIcon {
    static func image(_ symbol: String, tint: Color, background: Color) -> UIImage {
        let icon = Image(systemName: symbol)
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 44, height: 44)
            .background(background, in: .circle)
        let renderer = ImageRenderer(content: icon)
        renderer.scale = 3
        return (renderer.uiImage ?? UIImage()).withRenderingMode(.alwaysOriginal)
    }

    /// For cars with a knob. CarPlay would otherwise fill the whole disc with one color.
    static func focused(_ symbol: String) -> UIImage { image(symbol, tint: .black, background: .white) }
}

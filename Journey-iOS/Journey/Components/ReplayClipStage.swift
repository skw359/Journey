import SwiftUI
import MapKit

// Draws one moment of a replay video at a time, for the preview and the exporter.
final class ReplayClipStage: UIView, MKMapViewDelegate {
    private let mapView = ReplayMKMapView()
    private let overlay = UIHostingController(rootView: ReplayClipOverlay())
    private let marker = ReplayMarkerAnnotation()
    private var travelledLine: MKPolyline?
    private var travelledRenderer: MKPolylineRenderer?
    private var pins: [ReplayPinAnnotation] = []
    private var clip: ReplayClip?
    private var title = ""
    private var images: [String: UIImage] = [:]
    private var isLoading = false
    private var isRendering = false

    init() {
        super.init(frame: CGRect(origin: .zero, size: ReplayClip.size))
        clipsToBounds = true
        isUserInteractionEnabled = false
        backgroundColor = .black

        mapView.frame = bounds
        mapView.delegate = self
        // Keeps Apple's map credit clear of the stats.
        mapView.layoutMargins = UIEdgeInsets(top: 0, left: 14, bottom: ReplayClipOverlay.statsHeight, right: 14)
        addSubview(mapView)

        overlay.safeAreaRegions = []
        overlay.view.frame = bounds
        overlay.view.backgroundColor = .clear
        addSubview(overlay.view)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    var isMapBusy: Bool { isLoading || isRendering }

    func load(_ clip: ReplayClip, title: String, images: [String: UIImage]) {
        let isNewRoute = self.clip?.timeline !== clip.timeline || self.clip?.travel != clip.travel
        self.clip = clip
        self.title = title
        self.images = images
        mapView.removeAnnotations(pins)
        pins = []
        if isNewRoute { showRoute(clip.route) }
        show(at: 0)
    }

    func show(at time: TimeInterval) {
        guard let clip else { return }
        let place = clip.marker(at: time)
        mapView.camera = clip.camera(at: time).mapCamera
        marker.coordinate = place.point.coordinate
        // Uncovers the finish flag at the end.
        mapView.view(for: marker)?.alpha = 1 - clip.outroShare(at: time)
        travelledRenderer?.strokeEnd = CGFloat(place.lineFraction)
        travelledRenderer?.setNeedsDisplay()
        showPins(upTo: time, in: clip)

        let cue = clip.cue(at: time)
        overlay.rootView = ReplayClipOverlay(
            title: title,
            timeline: clip.timeline,
            sample: clip.stats(at: time),
            photo: cue.flatMap { images[$0.photo.id] },
            photoPresence: cue.map { Self.presence(of: $0, at: time) } ?? 0,
            outroShare: clip.outroShare(at: time)
        )
    }

    private static func presence(of cue: ReplayClip.Cue, at time: TimeInterval) -> Double {
        let fade = 0.25
        let share = min((time - cue.start) / fade, (cue.start + cue.duration - time) / fade, 1)
        return 1 - pow(1 - max(0, share), 3)
    }

    private func showRoute(_ points: [MKMapPoint]) {
        mapView.removeOverlays(mapView.overlays)
        mapView.removeAnnotations(mapView.annotations)
        travelledRenderer = nil
        // The map ignores a camera's pitch and heading unless these are on.
        mapView.isPitchEnabled = true
        mapView.isRotateEnabled = true

        let travelledLine = MKPolyline(points: points, count: points.count)
        self.travelledLine = travelledLine
        mapView.addOverlay(MKPolyline(points: points, count: points.count), level: .aboveRoads)
        mapView.addOverlay(travelledLine, level: .aboveRoads)
        marker.coordinate = points[0].coordinate
        mapView.addAnnotations([
            RouteEndpointAnnotation(coordinate: points[0].coordinate, isStart: true),
            RouteEndpointAnnotation(coordinate: points[points.count - 1].coordinate, isStart: false),
            marker
        ])
    }

    private func showPins(upTo time: TimeInterval, in clip: ReplayClip) {
        let reached = clip.cues.prefix { $0.start <= time }
        while pins.count > reached.count { mapView.removeAnnotation(pins.removeLast()) }
        for cue in reached.dropFirst(pins.count) {
            let pin = ReplayPinAnnotation(coordinate: cue.place, image: images[cue.photo.id])
            pins.append(pin)
            mapView.addAnnotation(pin)
        }
    }

    func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
        guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
        let isTravelled = line === travelledLine
        let renderer = MKPolylineRenderer(replayLine: line, isTravelled: isTravelled)
        if isTravelled {
            renderer.strokeEnd = 0
            travelledRenderer = renderer
        }
        return renderer
    }

    func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
        guard let pin = annotation as? ReplayPinAnnotation else { return mapView.replayMarkerView(for: annotation) }
        let view = mapView.dequeueReusableAnnotationView(withIdentifier: "ReplayPin")
            ?? MKAnnotationView(annotation: pin, reuseIdentifier: "ReplayPin")
        view.annotation = pin
        view.image = pin.thumbnail
        view.displayPriority = .required
        view.zPriority = .defaultUnselected
        return view
    }

    func mapViewWillStartLoadingMap(_ mapView: MKMapView) { isLoading = true }
    func mapViewDidFinishLoadingMap(_ mapView: MKMapView) { isLoading = false }
    func mapViewDidFailLoadingMap(_ mapView: MKMapView, withError error: Error) { isLoading = false }
    func mapViewWillStartRenderingMap(_ mapView: MKMapView) { isRendering = true }
    func mapViewDidFinishRenderingMap(_ mapView: MKMapView, fullyRendered: Bool) { isRendering = false }
}

private final class ReplayPinAnnotation: NSObject, MKAnnotation {
    let coordinate: CLLocationCoordinate2D
    let thumbnail: UIImage

    init(coordinate: CLLocationCoordinate2D, image: UIImage?) {
        self.coordinate = coordinate
        let side: CGFloat = 38
        let frame = CGRect(x: 0, y: 0, width: side, height: side)
        thumbnail = UIGraphicsImageRenderer(size: frame.size).image { _ in
            UIColor.white.setFill()
            UIBezierPath(ovalIn: frame).fill()
            UIBezierPath(ovalIn: frame.insetBy(dx: 2.5, dy: 2.5)).addClip()
            guard let image, image.size.width > 0, image.size.height > 0 else { return }
            let scale = side / min(image.size.width, image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(
                x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height
            ))
        }
    }
}

struct ReplayClipOverlay: View {
    static let statsHeight: CGFloat = 104

    var title = ""
    var timeline: ReplayTimeline?
    var sample: ReplaySample?
    var photo: UIImage?
    var photoPresence = 0.0
    var outroShare = 0.0

    @AppStorage(AppConstants.useMetricUnitsKey) private var useMetricUnits = false

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                header
                Spacer(minLength: 0)
                ZStack(alignment: .bottom) {
                    stats.opacity(1 - outroShare * 2)
                    totals.opacity(outroShare * 2 - 1)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 26)
                .frame(maxWidth: .infinity)
                .frame(height: Self.statsHeight + 40, alignment: .bottom)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .top, endPoint: .bottom))
            }

            if let photo {
                Image(uiImage: photo)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white, lineWidth: 4))
                    .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
                    .frame(width: 280, height: 250)
                    .scaleEffect(0.7 + 0.3 * photoPresence)
                    .opacity(photoPresence)
                    .position(x: ReplayClip.size.width / 2, y: 228)
            }
        }
        .foregroundStyle(.white)
        .frame(width: ReplayClip.size.width, height: ReplayClip.size.height)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
        .transaction { $0.animation = nil }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.montserrat(size: 20, weight: .bold))
                    .lineLimit(2)
                if let timeline, timeline.hasClock {
                    Text(Date(timeIntervalSince1970: timeline.sample(at: 0).time).formatted(date: .long, time: .omitted))
                        .font(.montserrat(size: 12, weight: .semibold))
                        .opacity(0.75)
                }
            }
            Spacer(minLength: 0)
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(height: 24)
        }
        .padding(.horizontal, 20)
        .padding(.top, 30)
        .padding(.bottom, 40)
        .background(LinearGradient(colors: [.black.opacity(0.75), .clear], startPoint: .top, endPoint: .bottom))
    }

    @ViewBuilder
    private var stats: some View {
        if let timeline, let sample {
            HStack(alignment: .bottom, spacing: 0) {
                if timeline.hasSpeed {
                    stat(
                        sample.speedMph.map { String(format: "%.0f", JourneyUnits.speed(fromMph: $0, useMetric: useMetricUnits)) },
                        unit: JourneyUnits.speedUnit(useMetric: useMetricUnits)
                    )
                }
                stat(
                    String(format: "%.1f", JourneyUnits.distance(fromMiles: sample.miles, useMetric: useMetricUnits)),
                    unit: JourneyUnits.distanceUnit(useMetric: useMetricUnits)
                )
                if timeline.hasElevation {
                    stat(
                        sample.elevationMeters.map { String(format: "%.0f", JourneyUnits.elevation(fromMeters: $0, useMetric: useMetricUnits)) },
                        unit: JourneyUnits.elevationUnit(useMetric: useMetricUnits)
                    )
                }
                if timeline.hasClock {
                    stat(ReplayClock.text(for: sample.time), unit: "time")
                }
            }
            .monospacedDigit()
        }
    }

    @ViewBuilder
    private var totals: some View {
        if let timeline {
            let start = timeline.sample(at: 0)
            let end = timeline.sample(at: timeline.duration)
            HStack(alignment: .bottom, spacing: 0) {
                stat(
                    DistanceFormatter.format(end.miles, useMetric: useMetricUnits),
                    unit: useMetricUnits ? "kilometers" : "miles",
                    size: 32
                )
                if timeline.hasClock {
                    stat(
                        DurationFormatter.formatReadable(compact: DurationFormatter.formatCompact(Int(end.time - start.time))),
                        unit: "duration",
                        size: 32
                    )
                }
            }
        }
    }

    private func stat(_ value: String?, unit: String, size: CGFloat = 24) -> some View {
        VStack(spacing: 1) {
            Text(value ?? "\u{2014}")
                .font(.montserrat(size: size, weight: .bold))
            Text(unit)
                .font(.montserrat(size: 11, weight: .semibold))
                .opacity(0.7)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .frame(maxWidth: .infinity)
    }
}

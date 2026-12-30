// Map for a journey replay: the travelled line, a moving marker and photo pop-ups.

import SwiftUI
import MapKit

enum ReplayCamera {
    case wholeRoute, follow, free
}

struct ReplayMapView: UIViewRepresentable {
    let timeline: ReplayTimeline
    let sample: ReplaySample
    let moment: ReplayMoment?
    let isPlaying: Bool
    let camera: ReplayCamera
    let isTilted: Bool
    let insets: UIEdgeInsets
    let reduceMotion: Bool
    let onUserGesture: () -> Void
    let onOpenPhoto: (String) -> Void

    func makeUIView(context: Context) -> MKMapView {
        let mapView = ReplayMKMapView()
        mapView.delegate = context.coordinator
        mapView.isRotateEnabled = false
        mapView.isPitchEnabled = false

        let coordinator = context.coordinator
        mapView.onResize = { [weak coordinator] mapView in coordinator?.update(mapView) }
        let gestures: [UIGestureRecognizer] = [
            UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.userMovedMap(_:))),
            UIPinchGestureRecognizer(target: coordinator, action: #selector(Coordinator.userMovedMap(_:))),
            UIRotationGestureRecognizer(target: coordinator, action: #selector(Coordinator.userMovedMap(_:)))
        ]
        for gesture in gestures {
            gesture.delegate = coordinator
            gesture.cancelsTouchesInView = false
            mapView.addGestureRecognizer(gesture)
        }
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.update(mapView)
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        private static let lineInterval: TimeInterval = 1.0 / 30
        private static let cameraLag: TimeInterval = 0.22
        // Following shows about this fraction of the journey at a time.
        private static let followShare = 1.0 / 6
        private static let closestViewMeters = 600.0
        // In 3D the marker sits lower, leaving more of the road ahead in view.
        private static let lookAheadShare = 0.15

        var parent: ReplayMapView
        private var timeline: ReplayTimeline?
        private var travelledLine: MKPolyline?
        private var travelledRenderer: MKPolylineRenderer?
        private let marker = ReplayMarkerAnnotation()
        private var photo: ReplayPhotoAnnotation?
        private var lastLineDraw: TimeInterval = 0
        private var lastCameraMove: TimeInterval = 0
        private var lastCamera: ReplayCamera?
        private var lastFitSize: CGSize = .zero
        private var lastFitInsets: UIEdgeInsets = .zero
        private var insets: UIEdgeInsets = .zero
        private var followRect: MKMapRect?
        private var followedPoint: MKMapPoint?
        private var isTilted = false
        private var wasPlaying = false
        private var flight: ReplayFlightCamera?

        init(parent: ReplayMapView) {
            self.parent = parent
        }

        func update(_ mapView: MKMapView) {
            guard mapView.bounds.width > 1, mapView.bounds.height > 1 else { return }
            insets = clearInsets(parent.insets, in: mapView.bounds.size)
            if parent.timeline !== timeline { showRoute(on: mapView) }
            marker.coordinate = parent.sample.point.coordinate
            drawTravelledLine()
            moveCamera(of: mapView)
            showPhoto(on: mapView)
        }

        // A phone on its side is too short for the full insets.
        private func clearInsets(_ wanted: UIEdgeInsets, in size: CGSize) -> UIEdgeInsets {
            var insets = wanted
            let most = size.height * 0.7
            if insets.top + insets.bottom > most {
                let scale = most / (insets.top + insets.bottom)
                insets.top *= scale
                insets.bottom *= scale
            }
            return insets
        }

        private func showRoute(on mapView: MKMapView) {
            timeline = parent.timeline
            mapView.removeOverlays(mapView.overlays)
            mapView.removeAnnotations(mapView.annotations)
            travelledRenderer = nil
            photo = nil

            let points = parent.timeline.points
            let wholeLine = MKPolyline(points: points, count: points.count)
            let travelledLine = MKPolyline(points: points, count: points.count)
            self.travelledLine = travelledLine
            mapView.addOverlay(wholeLine, level: .aboveRoads)
            mapView.addOverlay(travelledLine, level: .aboveRoads)

            marker.coordinate = parent.sample.point.coordinate
            mapView.addAnnotation(RouteEndpointAnnotation(coordinate: points[0].coordinate, isStart: true))
            mapView.addAnnotation(RouteEndpointAnnotation(coordinate: points[points.count - 1].coordinate, isStart: false))
            mapView.addAnnotation(marker)
        }

        private func drawTravelledLine() {
            guard let travelledRenderer else { return }
            let now = CACurrentMediaTime()
            guard !parent.isPlaying || now - lastLineDraw >= Self.lineInterval else { return }
            let fraction = CGFloat(parent.sample.lineFraction)
            guard travelledRenderer.strokeEnd != fraction else { return }
            lastLineDraw = now
            travelledRenderer.strokeEnd = fraction
            travelledRenderer.setNeedsDisplay()
        }

        private func showPhoto(on mapView: MKMapView) {
            guard photo?.moment != parent.moment else { return }
            if let photo { mapView.removeAnnotation(photo) }
            photo = nil
            guard let moment = parent.moment else { return }
            let coordinate = parent.timeline.sample(at: moment.elapsed).point.coordinate
            let y = mapView.convert(coordinate, toPointTo: mapView).y
            let isBelow = y < insets.top + ReplayPhotoAnnotationView.size.height + 30
            let photo = ReplayPhotoAnnotation(moment: moment, coordinate: coordinate, isBelow: isBelow)
            self.photo = photo
            mapView.addAnnotation(photo)
        }

        private func moveCamera(of mapView: MKMapView) {
            let isNewCamera = parent.camera != lastCamera || parent.isTilted != isTilted
            if parent.isTilted != isTilted { setTilted(parent.isTilted, on: mapView) }
            switch parent.camera {
            case .wholeRoute:
                let size = mapView.bounds.size
                if isNewCamera || size != lastFitSize || insets != lastFitInsets {
                    showWholeRoute(on: mapView, animated: isNewCamera && lastCamera != nil && !parent.reduceMotion)
                    lastFitSize = size
                    lastFitInsets = insets
                }
            case .follow:
                if isTilted {
                    fly(on: mapView, isNewCamera: isNewCamera)
                } else {
                    follow(on: mapView, isNewCamera: isNewCamera)
                }
            case .free:
                break
            }
            lastCamera = parent.camera
            wasPlaying = parent.isPlaying
        }

        // The map ignores a camera's pitch and heading unless these are on.
        private func setTilted(_ tilted: Bool, on mapView: MKMapView) {
            isTilted = tilted
            if !tilted { mapView.camera = turned(mapView.camera, pitch: 0) }
            mapView.isPitchEnabled = tilted
            mapView.isRotateEnabled = tilted
        }

        private func turned(_ camera: MKMapCamera, pitch: Double) -> MKMapCamera {
            MKMapCamera(
                lookingAtCenter: camera.centerCoordinate,
                fromDistance: camera.centerCoordinateDistance,
                pitch: CGFloat(pitch),
                heading: 0
            )
        }

        private func showWholeRoute(on mapView: MKMapView, animated: Bool) {
            guard isTilted else {
                mapView.setVisibleMapRect(wholeRouteRect, edgePadding: insets, animated: animated)
                return
            }
            // Fit the route looking straight down, then tilt from that distance.
            let before = ReplayFlightCamera(mapView.camera).mapCamera
            mapView.camera = turned(mapView.camera, pitch: 0)
            mapView.setVisibleMapRect(wholeRouteRect, edgePadding: insets, animated: false)
            let overview = turned(mapView.camera, pitch: ReplayFlightCamera.overviewPitch)
            if animated { mapView.camera = before }
            mapView.setCamera(overview, animated: animated)
        }

        private func fly(on mapView: MKMapView, isNewCamera: Bool) {
            let point = parent.sample.point
            let now = CACurrentMediaTime()
            let wait = isNewCamera ? 1.0 / 60 : now - lastCameraMove
            lastCameraMove = now
            let size = mapView.bounds.size
            if !isNewCamera, size == lastFitSize, let followedPoint, followedPoint.x == point.x, followedPoint.y == point.y {
                return
            }
            followedPoint = point
            lastFitSize = size

            var wanted = parent.insets
            wanted.top += size.height * Self.lookAheadShare
            let clear = clearInsets(wanted, in: size)
            let target = ReplayFlightCamera(
                following: parent.sample,
                in: parent.timeline,
                drop: Double((clear.top - clear.bottom) / 2 / size.height)
            )
            guard parent.isPlaying, lastCamera != nil else {
                flight = target
                mapView.setCamera(target.mapCamera, animated: (isNewCamera || wasPlaying) && lastCamera != nil)
                return
            }
            let from = (isNewCamera ? nil : flight) ?? ReplayFlightCamera(mapView.camera)
            let next = from.eased(toward: target, over: wait)
            flight = next
            mapView.camera = next.mapCamera
        }

        private var wholeRouteRect: MKMapRect {
            let points = parent.timeline.points
            let xs = points.map(\.x)
            let ys = points.map(\.y)
            let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
            let minY = ys.min() ?? 0, maxY = ys.max() ?? 0
            let smallest = MKMapPointsPerMeterAtLatitude(points[0].coordinate.latitude) * 300
            let width = max(maxX - minX, smallest)
            let height = max(maxY - minY, smallest)
            return MKMapRect(x: (minX + maxX - width) / 2, y: (minY + maxY - height) / 2, width: width, height: height)
        }

        private func follow(on mapView: MKMapView, isNewCamera: Bool) {
            let point = parent.sample.point
            let now = CACurrentMediaTime()
            let wait = now - lastCameraMove
            lastCameraMove = now
            if isNewCamera {
                followRect = mapView.visibleMapRect
            } else if let followedPoint, followedPoint.x == point.x, followedPoint.y == point.y {
                return
            }
            followedPoint = point

            let target = followTarget(for: point, in: mapView.bounds.size)
            guard parent.isPlaying, let from = followRect else {
                followRect = target
                mapView.setVisibleMapRect(target, animated: isNewCamera)
                return
            }
            let share = isNewCamera ? 0.05 : 1 - exp(-wait / Self.cameraLag)
            let next = MKMapRect(
                x: from.minX + (target.minX - from.minX) * share,
                y: from.minY + (target.minY - from.minY) * share,
                width: from.width + (target.width - from.width) * share,
                height: from.height + (target.height - from.height) * share
            )
            followRect = next
            mapView.setVisibleMapRect(next, animated: false)
        }

        // Puts the marker in the middle of the part of the map the controls leave clear.
        private func followTarget(for point: MKMapPoint, in size: CGSize) -> MKMapRect {
            let closest = MKMapPointsPerMeterAtLatitude(point.coordinate.latitude) * Self.closestViewMeters
            let scale = max(parent.timeline.lineLength * Self.followShare, closest) / min(size.width, size.height)
            let clearX = (insets.left + size.width - insets.right) / 2
            let clearY = (insets.top + size.height - insets.bottom) / 2
            return MKMapRect(
                x: point.x - clearX * scale,
                y: point.y - clearY * scale,
                width: size.width * scale,
                height: size.height * scale
            )
        }

        @objc func userMovedMap(_ gesture: UIGestureRecognizer) {
            if gesture.state == .began { parent.onUserGesture() }
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else { return MKOverlayRenderer(overlay: overlay) }
            let isTravelled = line === travelledLine
            let renderer = MKPolylineRenderer(replayLine: line, isTravelled: isTravelled)
            if isTravelled {
                renderer.strokeEnd = CGFloat(parent.sample.lineFraction)
                travelledRenderer = renderer
            }
            return renderer
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if let photo = annotation as? ReplayPhotoAnnotation {
                let id = "ReplayPhoto"
                let view = mapView.dequeueReusableAnnotationView(withIdentifier: id) as? ReplayPhotoAnnotationView
                    ?? ReplayPhotoAnnotationView(annotation: photo, reuseIdentifier: id)
                view.annotation = photo
                view.show(photo)
                return view
            }

            return mapView.replayMarkerView(for: annotation)
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let photo = view.annotation as? ReplayPhotoAnnotation else { return }
            mapView.deselectAnnotation(photo, animated: false)
            parent.onOpenPhoto(photo.moment.id)
        }
    }
}

extension MKPolylineRenderer {
    convenience init(replayLine line: MKPolyline, isTravelled: Bool) {
        self.init(polyline: line)
        lineCap = .round
        lineJoin = .round
        strokeColor = AppConstants.journeyGreenUIColor.withAlphaComponent(isTravelled ? 1 : 0.3)
        lineWidth = isTravelled ? 5 : 4
    }
}

extension MKMapView {
    func replayMarkerView(for annotation: MKAnnotation) -> MKAnnotationView? {
        let id: String
        let image: UIImage
        if let endpoint = annotation as? RouteEndpointAnnotation {
            id = endpoint.isStart ? "RouteStart" : "RouteEnd"
            image = endpoint.isStart ? RouteMarkerImages.start : RouteMarkerImages.end
        } else if annotation is ReplayMarkerAnnotation {
            id = "ReplayMarker"
            image = ReplayMarkerAnnotation.image
        } else {
            return nil
        }
        let view = dequeueReusableAnnotationView(withIdentifier: id)
            ?? MKAnnotationView(annotation: annotation, reuseIdentifier: id)
        view.annotation = annotation
        view.image = image
        view.isEnabled = false
        view.displayPriority = .required
        view.zPriority = annotation is ReplayMarkerAnnotation ? .defaultSelected : .defaultUnselected
        return view
    }
}

final class ReplayMKMapView: MKMapView {
    var onResize: ((MKMapView) -> Void)?
    private var laidOutSize: CGSize = .zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsCompass = false
        overrideUserInterfaceStyle = .dark
        insetsLayoutMarginsFromSafeArea = false
        layoutMargins = .zero
        let config = MKStandardMapConfiguration(emphasisStyle: .muted)
        config.pointOfInterestFilter = .excludingAll
        preferredConfiguration = config
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MapKit fits rects inside the safe area; the replay's insets already allow for it.
    override var safeAreaInsets: UIEdgeInsets { .zero }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        onResize?(self)
    }
}

final class ReplayMarkerAnnotation: MKPointAnnotation {
    static let image: UIImage = {
        let side: CGFloat = 32
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            AppConstants.journeyGreenUIColor.withAlphaComponent(0.28).setFill()
            UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: side, height: side)).fill()
            let dot = UIBezierPath(ovalIn: CGRect(x: 7.5, y: 7.5, width: side - 15, height: side - 15))
            AppConstants.journeyGreenUIColor.setFill()
            dot.fill()
            UIColor.white.setStroke()
            dot.lineWidth = 3
            dot.stroke()
        }
    }()
}

private final class ReplayPhotoAnnotation: NSObject, MKAnnotation {
    let moment: ReplayMoment
    let coordinate: CLLocationCoordinate2D
    let isBelow: Bool

    init(moment: ReplayMoment, coordinate: CLLocationCoordinate2D, isBelow: Bool) {
        self.moment = moment
        self.coordinate = coordinate
        self.isBelow = isBelow
    }
}

private final class ReplayPhotoAnnotationView: MKAnnotationView {
    static let size = CGSize(width: 148, height: 112)

    private let imageView = UIImageView()
    private let playIcon = UIImageView(image: UIImage(systemName: "play.circle.fill"))
    private let countLabel = UILabel()
    private var loading: Task<Void, Never>?

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        frame = CGRect(origin: .zero, size: Self.size)
        displayPriority = .required
        zPriority = .max

        imageView.frame = bounds
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.backgroundColor = UIColor(white: 0.16, alpha: 1)
        imageView.layer.cornerRadius = 14
        imageView.layer.borderWidth = 3
        imageView.layer.borderColor = UIColor.white.cgColor
        addSubview(imageView)

        playIcon.tintColor = .white
        playIcon.frame = CGRect(x: 10, y: Self.size.height - 34, width: 24, height: 24)
        addSubview(playIcon)

        countLabel.frame = CGRect(x: Self.size.width - 48, y: Self.size.height - 34, width: 38, height: 24)
        countLabel.font = UIFont(name: "Montserrat-SemiBold", size: 12)
        countLabel.textAlignment = .center
        countLabel.textColor = .white
        countLabel.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        countLabel.layer.cornerRadius = 8
        countLabel.clipsToBounds = true
        addSubview(countLabel)

        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loading?.cancel()
        imageView.image = nil
    }

    func show(_ annotation: ReplayPhotoAnnotation) {
        let distance = Self.size.height / 2 + 20
        centerOffset = CGPoint(x: 0, y: annotation.isBelow ? distance : -distance)

        let photos = annotation.moment.photos
        let first = photos.first
        playIcon.isHidden = first?.isVideo != true
        countLabel.isHidden = photos.count < 2
        countLabel.text = "+\(photos.count - 1)"
        accessibilityLabel = first?.isVideo == true ? "Open video" : "Open photo"

        loading?.cancel()
        guard let filename = first?.previewFilename else {
            imageView.image = nil
            return
        }
        loading = Task { [weak self] in
            let image = await JourneyPhotoCache.shared.image(for: filename, maxPixelSize: 480, thumbnail: true)
            guard !Task.isCancelled else { return }
            self?.imageView.image = image
        }
    }
}

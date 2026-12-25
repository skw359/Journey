// The car's map: the route so far, following the car or fitted to the screen.
//
// MapKit's live map draws one frame in CarPlay's window and then stops (seen in the iOS 26.5
// simulator), so this shows pictures of the map instead. While following, the picture is larger than
// the screen and glides under the car. A new one is made before the car reaches its edge.

import MapKit
import SwiftUI

struct CarPlayMapView: UIViewRepresentable {
    let route: [CLLocationCoordinate2D]
    let position: CLLocationCoordinate2D?
    let showsWholeRoute: Bool

    func makeUIView(context: Context) -> CarPlayMapCanvas { CarPlayMapCanvas() }

    func updateUIView(_ map: CarPlayMapCanvas, context: Context) {
        map.show(route: route, position: position, wholeRoute: showsWholeRoute)
    }
}

/// The part of the world a picture covers, and its size on screen.
struct CarPlayMapArea {
    /// How much road is visible from the top of the screen to the bottom.
    private static let followMeters: CLLocationDistance = 600
    /// How much larger than the screen the picture is while following.
    private static let followMargin = 2.0
    private static let routePadding: CGFloat = 28

    let rect: MKMapRect
    let size: CGSize
    let isWholeRoute: Bool

    private var pointsPerMapPoint: Double { size.width / rect.width }

    static func following(_ position: MKMapPoint, screen: CGSize) -> CarPlayMapArea {
        let visibleHeight = followMeters * MKMapPointsPerMeterAtLatitude(position.coordinate.latitude)
        let scale = visibleHeight / screen.height
        let size = CGSize(width: screen.width * followMargin, height: screen.height * followMargin)
        let width = size.width * scale, height = size.height * scale
        let rect = MKMapRect(x: position.x - width / 2, y: position.y - height / 2, width: width, height: height)
        return CarPlayMapArea(rect: rect, size: size, isWholeRoute: false)
    }

    /// - Parameter visible: The part of the screen that the dock and buttons leave free.
    static func wholeRoute(_ bounds: MKMapRect, screen: CGSize, visible: CGRect) -> CarPlayMapArea {
        let free = visible.insetBy(dx: routePadding, dy: routePadding)
        // Never closer than the following view, so a short route doesn't fill the screen.
        let latitude = MKMapPoint(x: bounds.midX, y: bounds.midY).coordinate.latitude
        let closest = followMeters * MKMapPointsPerMeterAtLatitude(latitude) / screen.height
        let scale = max(bounds.width / max(free.width, 1), bounds.height / max(free.height, 1), closest)
        let rect = MKMapRect(
            x: bounds.midX - free.midX * scale, y: bounds.midY - free.midY * scale,
            width: screen.width * scale, height: screen.height * scale
        )
        return CarPlayMapArea(rect: rect, size: screen, isWholeRoute: true)
    }

    func point(for mapPoint: MKMapPoint) -> CGPoint {
        CGPoint(x: (mapPoint.x - rect.minX) * pointsPerMapPoint, y: (mapPoint.y - rect.minY) * pointsPerMapPoint)
    }

    func mapPoint(at point: CGPoint) -> MKMapPoint {
        MKMapPoint(x: rect.minX + point.x / pointsPerMapPoint, y: rect.minY + point.y / pointsPerMapPoint)
    }

    /// Whether a new picture is due. Following, that's when the car is halfway from the middle to
    /// where the picture's edge would show. For the whole route, when the car leaves the free space.
    func isOutgrown(by position: MKMapPoint, visible: CGRect) -> Bool {
        let point = point(for: position)
        if isWholeRoute { return !visible.insetBy(dx: Self.routePadding / 2, dy: Self.routePadding / 2).contains(point) }
        return abs(point.x - size.width / 2) > size.width / 8 || abs(point.y - size.height / 2) > size.height / 8
    }
}

final class CarPlayMapCanvas: UIView {
    /// The time between updates, so movement never stops in between.
    private static let glide: CFTimeInterval = 1
    private static let retryDelay: TimeInterval = 10

    private let picture = UIImageView()
    private let line = CAShapeLayer()
    private let dot = UIView(frame: CGRect(x: 0, y: 0, width: 20, height: 20))

    private var routePoints: [MKMapPoint] = []
    private var routeBounds = MKMapRect.null
    private var position: MKMapPoint?
    private var wantsWholeRoute = false
    private var area: CarPlayMapArea?
    private var pictureTask: Task<Void, Never>?
    private var pendingArea: CarPlayMapArea?
    private var failedAt: Date?
    private var shownPointCount = 0

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        backgroundColor = .black
        isUserInteractionEnabled = false
        line.strokeColor = UIColor(CarPlayTheme.accent).cgColor
        line.fillColor = nil
        line.lineWidth = 6
        line.lineCap = .round
        line.lineJoin = .round
        dot.backgroundColor = UIColor(CarPlayTheme.accent)
        dot.layer.cornerRadius = 10
        dot.layer.borderWidth = 3
        dot.layer.borderColor = UIColor.white.cgColor
        dot.isHidden = true
        addSubview(picture)
        picture.layer.addSublayer(line)
        picture.addSubview(dot)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

    deinit { pictureTask?.cancel() }

    func show(route: [CLLocationCoordinate2D], position: CLLocationCoordinate2D?, wholeRoute: Bool) {
        if route.count < routePoints.count {
            routePoints = []
            routeBounds = .null
        }
        for coordinate in route[routePoints.count...] {
            let point = MKMapPoint(coordinate)
            routePoints.append(point)
            routeBounds = routeBounds.union(MKMapRect(origin: point, size: MKMapSize(width: 0, height: 0)))
        }
        self.position = position.map { MKMapPoint($0) }
        wantsWholeRoute = wholeRoute
        update(gliding: true)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        update(gliding: false)
    }

    /// The part of the screen that the dock and the round buttons leave free.
    private var visible: CGRect {
        let insets = window?.safeAreaInsets ?? .zero
        return bounds.inset(by: UIEdgeInsets(top: 0, left: insets.left, bottom: 0, right: insets.right))
    }

    private func update(gliding: Bool) {
        guard let position, bounds.width > 1, bounds.height > 1 else { return }
        let next = wantsWholeRoute && !routeBounds.isNull
            ? CarPlayMapArea.wholeRoute(routeBounds, screen: bounds.size, visible: visible)
            : CarPlayMapArea.following(position, screen: bounds.size)
        let isSameView = area?.isWholeRoute == next.isWholeRoute && area?.size == next.size
        if !isSameView {
            // Show the route right away; the map appears under it when its picture is ready.
            display(next, image: nil)
            requestPicture(of: next)
        } else if let area, area.isOutgrown(by: position, visible: visible) || (picture.image == nil && pendingArea == nil) {
            requestPicture(of: next)
        }
        place(gliding: gliding && isSameView)
    }

    private func display(_ new: CarPlayMapArea, image: UIImage?) {
        area = new
        picture.image = image
        picture.bounds = CGRect(origin: .zero, size: new.size)
        line.removeAnimation(forKey: "path")
    }

    private func requestPicture(of new: CarPlayMapArea) {
        // One at a time, unless the view has changed meanwhile.
        if let pendingArea, pendingArea.isWholeRoute == new.isWholeRoute, pendingArea.size == new.size { return }
        if let failedAt, Date().timeIntervalSince(failedAt) < Self.retryDelay { return }
        pictureTask?.cancel()
        pendingArea = new
        let options = MKMapSnapshotter.Options()
        options.mapRect = new.rect
        options.size = new.size
        let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = configuration
        options.traitCollection = UITraitCollection { traits in
            traits.userInterfaceStyle = .dark
            traits.displayScale = max(window?.screen.scale ?? 2, 1)
        }
        pictureTask = Task { [weak self] in
            let snapshot = try? await MKMapSnapshotter(options: options).start()
            guard !Task.isCancelled, let self else { return }
            pendingArea = nil
            failedAt = snapshot == nil ? Date() : nil
            guard let snapshot else { return }
            // Carry on from where the glide has got to, so the map doesn't jump.
            let shown = dot.layer.presentation().flatMap { layer in self.area?.mapPoint(at: layer.position) }
            display(new, image: snapshot.image)
            UIView.performWithoutAnimation { self.center(on: shown ?? self.position) }
            place(gliding: true)
        }
    }

    /// Lines everything up with the car's position. Core Animation does the gliding.
    private func place(gliding: Bool) {
        guard let area, let position else { return }
        let points = routePoints.map { area.point(for: $0) }
        let path = Self.path(points)

        guard gliding, !dot.isHidden else {
            UIView.performWithoutAnimation { center(on: position) }
            dot.isHidden = false
            line.removeAnimation(forKey: "path")
            setPath(path)
            return
        }
        // The end of the line grows with the dot. Paths only animate between equal numbers of points,
        // so the old one waits at its last point.
        if shownPointCount > 0, points.count > shownPointCount {
            let old = points.prefix(shownPointCount)
            let waiting = Array(repeating: old[shownPointCount - 1], count: points.count - shownPointCount)
            let growth = CABasicAnimation(keyPath: "path")
            growth.fromValue = Self.path(Array(old) + waiting)
            growth.toValue = path
            growth.duration = Self.glide
            growth.timingFunction = CAMediaTimingFunction(name: .linear)
            line.add(growth, forKey: "path")
        }
        setPath(path)
        UIView.animate(withDuration: Self.glide, delay: 0, options: [.curveLinear, .beginFromCurrentState]) {
            self.center(on: position)
        }
    }

    private func center(on position: MKMapPoint?) {
        guard let area, let position else { return }
        let car = area.point(for: position)
        dot.center = car
        picture.center = area.isWholeRoute
            ? CGPoint(x: bounds.midX, y: bounds.midY)
            : CGPoint(x: visible.midX - car.x + area.size.width / 2, y: visible.midY - car.y + area.size.height / 2)
    }

    private func setPath(_ path: CGPath) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        line.path = path
        CATransaction.commit()
        shownPointCount = routePoints.count
    }

    private static func path(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        return path
    }
}

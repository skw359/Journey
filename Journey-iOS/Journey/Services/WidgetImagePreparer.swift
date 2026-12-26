// Gets the pictures the Last Journey and Memories widgets need: route maps and cover photos.

import CoreLocation
import MapKit
import WidgetKit

final class WidgetImagePreparer {
    static let shared = WidgetImagePreparer()

    /// Days of memories to have ready, in case the app isn't opened for a while.
    private nonisolated static let daysAhead = 7

    private var task: Task<Void, Never>?

    /// Makes only what's missing, so it's cheap to call whenever the journey list arrives.
    func prepare(_ snapshot: JourneySnapshot) {
        guard let account = JourneyAccount.current else { return }
        task?.cancel()
        task = Task(priority: .utility) { await run(snapshot, account: account) }
    }

    func clear() {
        task?.cancel()
        WidgetImages.removeAll()
    }

    private func run(_ snapshot: JourneySnapshot, account: String) async {
        let isCurrent = { !Task.isCancelled && JourneyAccount.current == account }

        if let latest = snapshot.latest, await makeMaps(for: latest, withOutline: true, isCurrent: isCurrent) {
            reload(JourneySnapshot.lastJourneyWidgetKind)
        }

        let memories = await Self.upcomingMemories(in: snapshot)
        var hasNewPictures = false
        for entry in memories {
            guard isCurrent() else { break }
            if await makePhoto(for: entry, isCurrent: isCurrent) {
                hasNewPictures = true
            } else if !hasPhoto(entry), await makeMaps(for: entry, isCurrent: isCurrent) {
                hasNewPictures = true
            }
        }
        if hasNewPictures { reload(MemoryShuffle.widgetKind) }

        guard isCurrent() else { return }
        var kept: Set<String> = []
        for entry in memories + [snapshot.latest].compactMap({ $0 }) {
            if let photo = WidgetImages.photoName(entry) { kept.insert(photo) }
            for shape in WidgetImages.Shape.allCases {
                let map = WidgetImages.mapName(entry, shape)
                kept.insert(WidgetImages.exists(map) ? map : WidgetImages.outlineName(entry, shape))
            }
        }
        WidgetImages.removeAll(except: kept)
    }

    @concurrent
    private nonisolated static func upcomingMemories(in snapshot: JourneySnapshot) async -> [JourneySnapshot.Entry] {
        var seen: Set<String> = []
        return (0..<daysAhead)
            .compactMap { Calendar.current.date(byAdding: .day, value: $0, to: .now) }
            .flatMap { snapshot.memories(on: $0) }
            .map(\.entry)
            .filter { seen.insert($0.id).inserted }
    }

    private func hasPhoto(_ entry: JourneySnapshot.Entry) -> Bool {
        WidgetImages.photoName(entry).map(WidgetImages.exists) ?? false
    }

    /// Returns whether a new photo was saved.
    private func makePhoto(for entry: JourneySnapshot.Entry, isCurrent: () -> Bool) async -> Bool {
        guard isCurrent(), let photo = entry.photo, let name = WidgetImages.photoName(entry), !WidgetImages.exists(name),
              let image = await JourneyPhotoCache.shared.image(for: photo, maxPixelSize: 1200, thumbnail: true),
              isCurrent() else { return false }
        return await Self.save(image, as: name)
    }

    /// Returns whether a new picture was saved. iOS may not draw maps while the app is in the
    /// background, so the outline is saved first and stays until there is a map.
    private func makeMaps(for entry: JourneySnapshot.Entry, withOutline: Bool = false, isCurrent: () -> Bool) async -> Bool {
        let missing = WidgetImages.Shape.allCases.filter { !WidgetImages.exists(WidgetImages.mapName(entry, $0)) }
        guard !missing.isEmpty, isCurrent(),
              let detail = try? await APIService.shared.fetchJourneyDetail(id: entry.id, maxPoints: 400) else { return false }
        let route = detail.routeCoordinates
        guard route.count >= 2, isCurrent() else { return false }

        var hasNewPictures = false
        if withOutline {
            for shape in missing where !WidgetImages.exists(WidgetImages.outlineName(entry, shape)) {
                let outline = Self.outline(of: route, shape: shape)
                if await Self.save(outline, as: WidgetImages.outlineName(entry, shape)) { hasNewPictures = true }
            }
            if hasNewPictures { reload(JourneySnapshot.lastJourneyWidgetKind) }
        }

        for shape in missing {
            let request = RouteSnapshotRequest(journeyID: "widget-\(entry.id)", route: RouteSnapshotRequest.signature(of: route), size: shape.size, insets: shape.insets, lineWidth: 4)
            guard let map = await RouteSnapshotCache.shared.image(for: request, coordinates: route, scale: 3),
                  isCurrent() else { continue }
            if await Self.save(map, as: WidgetImages.mapName(entry, shape)) { hasNewPictures = true }
        }
        return hasNewPictures
    }

    @concurrent
    private nonisolated static func save(_ image: UIImage, as name: String) async -> Bool {
        (try? WidgetImages.save(image, as: name)) != nil
    }

    static func outline(of route: [CLLocationCoordinate2D], shape: WidgetImages.Shape) -> UIImage {
        let size = shape.size
        let area = RouteSnapshotCache.mapRect(fitting: route, in: size, insets: shape.insets)
        let points = route.map { coordinate in
            let point = MKMapPoint(coordinate)
            return CGPoint(x: (point.x - area.minX) / area.width * size.width,
                           y: (point.y - area.minY) / area.height * size.height)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.07, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let path = UIBezierPath()
            path.move(to: points[0])
            points.dropFirst().forEach { path.addLine(to: $0) }
            path.lineWidth = 4
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            context.cgContext.setShadow(offset: .zero, blur: 36, color: AppConstants.journeyGreenUIColor.cgColor)
            AppConstants.journeyGreenUIColor.setStroke()
            path.stroke()
        }
    }

    private func reload(_ kind: String) {
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
    }
}

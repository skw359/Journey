// Pictures the app leaves in the App Group for the widgets, which have too little memory to make
// maps or download photos themselves.

import ImageIO
import UIKit

nonisolated struct WidgetPicture {
    let image: UIImage
    /// Maps have Apple's credit in the bottom corner, so their text goes at the top.
    let isPhoto: Bool
}

nonisolated enum WidgetImages {
    /// The sizes maps are drawn in, close to the widgets on the largest iPhones.
    enum Shape: String, CaseIterable {
        case small, medium, large

        var size: CGSize {
            switch self {
            case .small: CGSize(width: 170, height: 170)
            case .medium: CGSize(width: 364, height: 170)
            case .large: CGSize(width: 364, height: 382)
            }
        }

        /// Keeps the route clear of the widget's text, which goes at the top or left.
        var insets: UIEdgeInsets {
            switch self {
            case .small: UIEdgeInsets(top: 86, left: 30, bottom: 36, right: 50)
            case .medium: UIEdgeInsets(top: 24, left: 170, bottom: 24, right: 28)
            case .large: UIEdgeInsets(top: 130, left: 40, bottom: 44, right: 40)
            }
        }

        static func fitting(_ size: CGSize) -> Shape {
            if size.width > size.height * 1.5 { return .medium }
            return size.height < 250 ? .small : .large
        }
    }

    private static var directory: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: JourneySnapshot.appGroup)?
            .appendingPathComponent("WidgetImages", isDirectory: true)
    }

    // The distance is in the name so that a trimmed journey gets a new map.
    static func mapName(_ entry: JourneySnapshot.Entry, _ shape: Shape) -> String {
        fileName("map", entry.id, String(Int(entry.miles * 100)), shape.rawValue)
    }

    /// The route without a map behind it, for when iOS won't draw one in the background.
    static func outlineName(_ entry: JourneySnapshot.Entry, _ shape: Shape) -> String {
        fileName("outline", entry.id, String(Int(entry.miles * 100)), shape.rawValue)
    }

    static func photoName(_ entry: JourneySnapshot.Entry) -> String? {
        entry.photo.map { fileName("photo", entry.id, $0) }
    }

    private static func fileName(_ parts: String...) -> String {
        let name = parts.joined(separator: "-").map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") ? $0 : "_" }
        return String(name.suffix(200)) + ".jpg"
    }

    static func exists(_ name: String) -> Bool {
        directory.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent(name).path) } ?? false
    }

    static func save(_ image: UIImage, as name: String) throws {
        guard let directory, let data = image.jpegData(compressionQuality: 0.85) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: directory.appendingPathComponent(name),
                       options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func removeAll(except keep: Set<String> = []) {
        guard let directory,
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for name in names where !keep.contains(name) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    /// The journey's best picture: its cover photo if wanted, then its map, then its outline.
    static func pictureName(for entry: JourneySnapshot.Entry, shape: Shape, preferPhoto: Bool) -> String? {
        let photo = preferPhoto ? photoName(entry) : nil
        return [photo, mapName(entry, shape), outlineName(entry, shape)].compactMap { $0 }.first(where: exists)
    }

    /// Cropped to fill the widget and darkened behind the text. The shade is part of the picture
    /// because tinted Home Screens would turn a black gradient view white.
    static func picture(for entry: JourneySnapshot.Entry, filling size: CGSize, scale: CGFloat, preferPhoto: Bool) -> WidgetPicture? {
        let shape = Shape.fitting(size)
        guard size.width > 0, size.height > 0,
              let name = pictureName(for: entry, shape: shape, preferPhoto: preferPhoto),
              let url = directory?.appendingPathComponent(name) else { return nil }
        let isPhoto = name == photoName(entry)
        return autoreleasepool {
            guard let source = downsampled(url, maxPixelSize: max(size.width, size.height) * scale * 1.4) else { return nil }
            let format = UIGraphicsImageRendererFormat()
            format.scale = scale
            format.opaque = true
            format.preferredRange = .standard
            let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
                let fill = max(size.width / source.size.width, size.height / source.size.height)
                let drawn = CGSize(width: source.size.width * fill, height: source.size.height * fill)
                source.draw(in: CGRect(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2,
                                       width: drawn.width, height: drawn.height))
                let colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(isPhoto ? 0.8 : 0.65).cgColor] as CFArray
                if let shade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                    let (start, end) = isPhoto
                        ? (CGPoint(x: 0, y: size.height * 0.15), CGPoint(x: 0, y: size.height))
                        : shape == .medium
                        ? (CGPoint(x: size.width * 0.65, y: 0), .zero)
                        : (CGPoint(x: 0, y: size.height * 0.65), .zero)
                    context.cgContext.drawLinearGradient(shade, start: start, end: end, options: [])
                }
            }
            return WidgetPicture(image: image, isPhoto: isPhoto)
        }
    }

    private static func downsampled(_ url: URL, maxPixelSize: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options).map { UIImage(cgImage: $0) }
    }
}

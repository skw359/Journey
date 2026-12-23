// The car's first screen: the watch app's Record Journey button, centered on black.

import CarPlay
import SwiftUI

enum CarPlayStartScreen {
    static func make(scale: CGFloat, record: @escaping () -> Void) -> CPListTemplate {
        // CarPlay centers a row with a single grid element, and rounds and sizes its picture.
        let size = CPListImageRowItemGridElement.maximumImageSize
        let button = CPListImageRowItemGridElement(image: draw(CarPlayRecordButton(), size: size, scale: scale))
        button.accessibilityLabel = "Record Journey"
        let row = CPListImageRowItem(text: nil, gridElements: [button], allowsMultipleLines: false)
        row.listImageRowHandler = { _, _, completion in
            record()
            completion()
        }
        return CPListTemplate(
            title: nil, listHeader: blackHeader, sections: [CPListSection(items: [row])], assistantCellConfiguration: nil
        )
    }

    /// CarPlay has no setting for the background, but colors the whole screen to match a list
    /// header's picture. A black one is as dark as it gets, about #121313.
    /// In the iOS 26.5 simulator, `wantsAdaptiveBackgroundStyle` keeps CarPlay's own process at about
    /// 30% of a core while this screen shows. It stops when recording starts.
    private static var blackHeader: CPListTemplateDetailsHeader {
        // The widest shape CarPlay allows, so the header takes the least height.
        let picture = draw(Color.black, size: CGSize(width: 180, height: 100), scale: 1)
        let header = CPListTemplateDetailsHeader(
            thumbnail: CPThumbnailImage(image: picture), title: nil, subtitle: nil, actionButtons: []
        )
        header.wantsAdaptiveBackgroundStyle = true
        return header
    }

    private static func draw(_ view: some View, size: CGSize, scale: CGFloat) -> UIImage {
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height))
        renderer.scale = max(scale, 1)
        renderer.isOpaque = true
        return (renderer.uiImage ?? UIImage()).withRenderingMode(.alwaysOriginal)
    }
}

/// The watch's button, stacked to fit CarPlay's square. Drawn at 220 points and shown at about 70
/// on a small car screen, so the text is large.
struct CarPlayRecordButton: View {
    // The same colors as `accent` and `primaryButton` in the watch app's Theme.swift.
    private static let accent = Color(hex: "#00FF81")
    private static let background = Color(hex: "#0C3617")

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(Self.accent)
            Text("Record\nJourney")
                .font(.system(size: 44, weight: .semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Self.background)
        .environment(\.dynamicTypeSize, .large)
    }
}

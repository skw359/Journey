// A full screen Journey draws itself on the car's display, and the colors those screens share.
//
// Only navigation apps can do this, and CarPlay never sends their screens' taps to the app. It does
// show or hide the navigation bar over the screen on every tap. The bar here is empty, so that can't
// be seen, but it changes the safe area, which is how a tap is noticed.

import CarPlay
import SwiftUI

/// The watch app's colors.
enum CarPlayTheme {
    static let accent = color(0x00FF81)
    static let caption = color(0x05DF73)
    static let place = color(0xBEE0EC)
    static let dim = color(0x8A8A8E)
    static let tick = color(0x7A7A7A)
    static let aligned = color(0x34C759)
    static let pointer = color(0xFF3B30)
    static let primaryButton = color(0x0C3617)
    static let roundButton = color(0x292929)
    static let stop = color(0xFF2727)
    static let stopButton = color(0x220100)

    private static func color(_ hex: UInt32) -> Color {
        Color(
            red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255
        )
    }
}

final class CarPlayCanvas {
    let template = CPMapTemplate()
    private let window: CPWindow
    private let controller: CarPlayCanvasController
    private var backupTask: Task<Void, Never>?

    /// - Parameters:
    ///   - backupTitle: Names a real button for the same action, in case a car or a later iOS doesn't
    ///     show taps this way. It's added once the bar has hidden itself, so it only appears if a tap
    ///     brings back the bar and nothing else happens.
    ///   - onTap: Runs when the screen is tapped anywhere.
    init(window: CPWindow, content: some View, backupTitle: String? = nil, onTap: (() -> Void)? = nil) {
        self.window = window
        controller = CarPlayCanvasController(content: content, onTap: onTap)
        template.automaticallyHidesNavigationBar = true
        guard let backupTitle, let onTap else { return }
        let template = template
        backupTask = Task {
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            template.trailingNavigationBarButtons = [CPBarButton(title: backupTitle) { _ in onTap() }]
        }
    }

    deinit { backupTask?.cancel() }

    func show(on interfaceController: CPInterfaceController) {
        window.rootViewController = controller
        settle()
        interfaceController.setRootTemplate(template, animated: false, completion: nil)
    }

    /// Call after changing what the screen shows. SwiftUI doesn't redraw by itself in CarPlay's window:
    /// changes, timelines and animations all wait for the next layout.
    func redraw() {
        controller.view.setNeedsLayout()
        controller.view.layoutIfNeeded()
    }

    /// Call when the screen comes back into view, because CarPlay shows the bar again by itself then.
    func settle() { controller.settle() }
}

/// Tells taps from the times CarPlay moves the navigation bar by itself.
struct CarPlayTapDetector {
    /// The bar moves by itself just after the screen appears.
    private static let settleTime: TimeInterval = 0.5
    /// CarPlay hides an unused bar after 5 seconds. Hiding sooner than this means a tap.
    private static let shortestAutoHide: TimeInterval = 4.5

    private var isBarVisible = true
    private var shownAt: TimeInterval
    private var readyAt: TimeInterval

    init(now: TimeInterval) {
        shownAt = now
        readyAt = now + Self.settleTime
    }

    mutating func settle(now: TimeInterval) {
        shownAt = now
        readyAt = now + Self.settleTime
    }

    /// Returns whether a tap moved the bar.
    mutating func barChanged(isVisible: Bool, now: TimeInterval) -> Bool {
        guard isVisible != isBarVisible else { return false }
        isBarVisible = isVisible
        let wasVisibleFor = now - shownAt
        if isVisible { shownAt = now }
        guard now >= readyAt else { return false }
        return isVisible || wasVisibleFor < Self.shortestAutoHide
    }
}

private final class CarPlayCanvasController: UIHostingController<AnyView> {
    private let onTap: (() -> Void)?
    private var detector = CarPlayTapDetector(now: ProcessInfo.processInfo.systemUptime)

    init(content: some View, onTap: (() -> Void)?) {
        self.onTap = onTap
        super.init(rootView: AnyView(content.background(.black).environment(\.dynamicTypeSize, .large)))
        // The watch's look is black in the daytime too.
        overrideUserInterfaceStyle = .dark
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) isn't used") }

    func settle() { detector.settle(now: ProcessInfo.processInfo.systemUptime) }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        let isTap = detector.barChanged(isVisible: view.safeAreaInsets.top > 0, now: ProcessInfo.processInfo.systemUptime)
        let scene = (view.window as? CPWindow)?.templateApplicationScene
        if isTap, scene?.activationState == .foregroundActive { onTap?() }
    }
}

/// Sizes a screen from the watch's proportions. The sides stay clear of the dock and the round
/// buttons. The top is ignored, so nothing moves when the bar appears.
struct CarPlayScaled<Content: View>: View {
    /// The space left on a small car screen, which is 400 x 240 points.
    private static var base: CGSize { CGSize(width: 300, height: 228) }

    /// Gets the scale and the free space.
    @ViewBuilder let content: (CGFloat, CGSize) -> Content

    var body: some View {
        GeometryReader { screen in
            content(min(screen.size.width / Self.base.width, screen.size.height / Self.base.height), screen.size)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea(edges: .vertical)
    }
}

/// The watch's wide button. It's a picture: taps on the screen come through `CarPlayCanvas`.
struct CarPlayWideButton: View {
    let title: String
    var showsDot = false
    let scale: CGFloat

    var body: some View {
        HStack(spacing: 12 * scale) {
            if showsDot {
                Circle().fill(CarPlayTheme.accent).frame(width: 20 * scale, height: 20 * scale)
            }
            Text(title)
                .font(.system(size: 24 * scale, weight: .semibold))
                .foregroundStyle(.white)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(CarPlayTheme.primaryButton, in: .rect(cornerRadius: 20 * scale))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

// Year in Review motion; everything lands at once under Reduce Motion.

import SwiftUI

nonisolated struct RiseInRenderer: TextRenderer, Animatable {
    var progress: Double

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var slices: [Text.Layout.RunSlice] = []
        for line in layout {
            for run in line {
                for slice in run {
                    slices.append(slice)
                }
            }
        }
        guard !slices.isEmpty else { return }
        let stagger = 0.55 / Double(slices.count)
        for (index, slice) in slices.enumerated() {
            let t = min(1, max(0, (progress - Double(index) * stagger) / 0.45))
            let eased = 1 - pow(1 - t, 3)
            var copy = context
            copy.opacity = eased
            copy.translateBy(x: 0, y: (1 - eased) * slice.typographicBounds.rect.height * 0.7)
            copy.draw(slice)
        }
    }
}

struct RevealText: View {
    let text: String
    let active: Bool
    var delay: Double = 0
    var duration: Double = 1.1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var progress = 0.0

    var body: some View {
        Text(text)
            .textRenderer(RiseInRenderer(progress: reduceMotion ? 1 : progress))
            .onChange(of: active, initial: true) { _, isActive in
                guard isActive, progress == 0 else { return }
                withAnimation(.easeOut(duration: duration).delay(delay)) { progress = 1 }
            }
    }
}

struct RollingNumber: View {
    let value: Double
    var digits = 0
    let active: Bool
    var steps = 9
    // Off where several numbers roll at once.
    var haptics = true
    var onStep: (() -> Void)?
    var onLand: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = 0.0
    @State private var started = false
    @State private var tick = 0
    @State private var landed = false

    var body: some View {
        Text(YearReviewFormat.number(shown, digits: digits))
            .monospacedDigit()
            .contentTransition(.numericText(value: shown))
            .sensoryFeedback(.selection, trigger: tick) { _, _ in haptics }
            .sensoryFeedback(.impact(weight: .medium), trigger: landed) { _, didLand in haptics && didLand }
            .accessibilityLabel(YearReviewFormat.number(value, digits: digits))
            .task(id: active) { await roll() }
    }

    private func roll() async {
        guard active, !started else { return }
        started = true
        if reduceMotion {
            shown = value
            return
        }
        let scale = pow(10, Double(digits))
        for i in 1...steps {
            let t = Double(i) / Double(steps)
            let eased = 1 - pow(1 - t, 3)
            let next = i == steps ? value : (value * eased * scale).rounded() / scale
            withAnimation(.snappy(duration: 0.2 + 0.035 * Double(i))) { shown = next }
            if i < steps {
                tick += 1
                onStep?()
            }
            try? await Task.sleep(for: .milliseconds(80 + 24 * i))
            if Task.isCancelled {
                shown = value
                return
            }
        }
        landed = true
        onLand?()
    }
}

private struct RevealModifier: ViewModifier {
    let active: Bool
    let delay: Double
    let distance: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shown = active || reduceMotion
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : distance)
            .animation(reduceMotion ? nil : .spring(duration: 0.9, bounce: 0.15).delay(delay), value: active)
    }
}

extension View {
    func reveal(_ active: Bool, delay: Double = 0, distance: CGFloat = 24) -> some View {
        modifier(RevealModifier(active: active, delay: delay, distance: distance))
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var y: CGFloat = 0
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            var row = rows[rows.count - 1]
            if !row.indices.isEmpty && row.width + spacing + size.width > width {
                let y = row.y + row.height + spacing
                rows.append(Row(indices: [], y: y))
                row = rows[rows.count - 1]
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}

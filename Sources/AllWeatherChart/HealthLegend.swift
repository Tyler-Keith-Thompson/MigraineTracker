import DesignSystem
import SwiftUI

/// The legend of the sleep and the heart rate variability on the chart of all the weather: a small drawing
/// of each mark beside a line or two on what it is, the drawing over the words at the accessibility text sizes.
package struct HealthLegend: View {
    /// What it says, and of which kinds.
    package let words: HealthLegendWords
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledSpacing(.withinItem) private var lineSpacing
    @ScaledSpacing(.betweenItems) private var rowSpacing

    /// The legend saying `words`.
    package init(_ words: HealthLegendWords) {
        self.words = words
    }

    package var body: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            ForEach(words.quantities, id: \.self) { quantity in
                row(words.marks(of: quantity)) {
                    HealthMarkSample(quantity: quantity, part: .marks(besideUsual: words.holdsUsual))
                }
            }
            if words.holdsUsual {
                row(words.usual) {
                    ForEach(words.quantities, id: \.self) { HealthMarkSample(quantity: $0, part: .usual) }
                }
            }
            row([words.touch, words.reason]) {
                Image(systemName: "hand.tap")
                    .font(.bodyRegular)
                    .foregroundStyle(Color.inkMuted)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("healthLegend")
    }

    /// `lines` beside `sample`, which VoiceOver passes over, reading the lines as one.
    private func row(_ lines: [String], @ViewBuilder sample: () -> some View) -> some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: lineSpacing))
            : AnyLayout(HStackLayout(alignment: .center, spacing: rowSpacing))
        return layout {
            HealthSampleRow(content: sample)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lines, id: \.self) { InlineNote($0) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The room one row's drawing takes, the same for each, so the words line up.
private struct HealthSampleRow<Content: View>: View {
    @ViewBuilder let content: Content
    @ScaledMetric(relativeTo: .footnote) private var width: CGFloat = 40
    @ScaledMetric(relativeTo: .footnote) private var height: CGFloat = 28
    @ScaledSpacing(.withinItem) private var spacing

    var body: some View {
        HStack(spacing: spacing) { content }
            .frame(width: width, height: height)
    }
}

/// A piece of the plot, drawn small: some of a series' marks with a gap among them, or one well below the
/// line of what is usual.
private struct HealthMarkSample: View {
    let quantity: HealthSeries.Quantity
    let part: Part

    enum Part {
        /// Two marks and a gap, as strong as they are drawn with a line of what is usual, or without.
        case marks(besideUsual: Bool)
        /// The line of what is usual over a mark well below it.
        case usual
    }

    var body: some View {
        Canvas { context, size in
            let color = OverlaidSeries.health(quantity).color
            switch part {
            case .marks(let besideUsual):
                let opacity = quantity.markOpacity(isWellBelowUsual: false, hasUsual: besideUsual, isForward: false)
                for (place, height) in [(0.0, 0.65), (2.0, 0.95)] {
                    let slot = CGRect(x: size.width * place / 3, y: 0, width: size.width / 3, height: size.height)
                    draw(at: height, in: slot, color.opacity(opacity), isWellBelowUsual: false, &context)
                }
            case .usual:
                draw(at: 0.4, in: CGRect(origin: .zero, size: size).insetBy(dx: size.width / 4, dy: 0), color, isWellBelowUsual: true, &context)
                let line = Path { path in
                    path.move(to: CGPoint(x: 0, y: size.height * 0.2))
                    path.addLine(to: CGPoint(x: size.width, y: size.height * 0.2))
                }
                context.stroke(line, with: .color(color), lineWidth: HealthSeries.Quantity.usualLineWidth)
            }
        }
    }

    /// Draws one mark `height` of the way up `slot`.
    private func draw(at height: Double, in slot: CGRect, _ color: Color, isWellBelowUsual: Bool, _ context: inout GraphicsContext) {
        let top = slot.height * (1 - height)
        switch quantity {
        case .sleep:
            context.fill(Path(CGRect(x: slot.minX, y: top, width: slot.width, height: slot.height - top)), with: .color(color))
        case .heartRateVariability:
            let width = HealthSeries.Quantity.levelWidth(isWellBelowUsual: isWellBelowUsual)
            // Its round ends inside the slot, and its whole thickness inside the drawing.
            let level = Path { path in
                path.move(to: CGPoint(x: slot.minX + width / 2, y: max(top, width / 2)))
                path.addLine(to: CGPoint(x: slot.maxX - width / 2, y: max(top, width / 2)))
            }
            context.stroke(level, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }
}

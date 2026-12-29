import DesignSystem
import SwiftUI

/// A piece of the plot, drawn small: some of a series' marks with a gap among them, or one well below the
/// line of what is usual.
struct HealthMarkSample: View {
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

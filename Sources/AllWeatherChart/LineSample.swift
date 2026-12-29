import DesignSystem
import SwiftUI

/// A piece of a chart's lines, drawn small for its legend.
struct LineSample: View {
    let line: Line

    enum Line: Hashable {
        /// A line of a single chart, broken.
        case single
        /// The line of `series` on the chart of all the weather, broken.
        case broken(OverlaidSeries)
        /// The barometer's line leaving the pressure's.
        case barometerBesidePressure
    }

    var body: some View {
        Canvas { context, size in
            /// Strokes `height`, a share of the drawing's, from its foot, over a stretch of its width.
            func stroke(over span: ClosedRange<Double>, _ color: Color, width: CGFloat, height: (Double) -> Double) {
                let path = Path { path in
                    path.addLines(stride(from: span.lowerBound, through: span.upperBound, by: 0.02).map { across in
                        CGPoint(x: size.width * across, y: size.height * (1 - height(across)))
                    })
                }
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineJoin: .round))
            }
            switch line {
            case .single, .broken:
                func wave(_ across: Double) -> Double { 0.5 + 0.35 * sin(across * 2 * .pi) }
                stroke(over: 0 ... 0.36, color, width: 2, height: wave)
                stroke(over: 0.64 ... 1, color, width: 2, height: wave)
            case .barometerBesidePressure:
                func pressure(_ across: Double) -> Double { 0.7 + 0.12 * sin(across * 2 * .pi) }
                func dip(_ across: Double) -> Double { across > 0.25 ? pow(sin((across - 0.25) / 0.75 * .pi), 2) : 0 }
                stroke(over: 0 ... 1, OverlaidSeries.weather(.pressure).color, width: 3, height: pressure)
                stroke(over: 0 ... 1, color, width: 2) { pressure($0) - 0.08 - 0.45 * dip($0) }
            }
        }
    }

    private var color: Color {
        switch line {
        case .single: TimelineLine.Look().color
        case .broken(let series): series.color
        case .barometerBesidePressure: OverlaidSeries.barometer.color
        }
    }
}

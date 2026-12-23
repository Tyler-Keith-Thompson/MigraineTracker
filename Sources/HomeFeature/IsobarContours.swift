import DesignSystem
import SwiftUI

// On a weather map, isobars join the places of equal pressure. These draw the day's own line again,
// stacked down the reading's height, each a little steeper than the one above, so the texture behind
// the figure is the day the person is reading: flat on a calm day, swinging on a stormy one. Faint
// enough to read the figure over in both modes, and hidden from VoiceOver, as it only decorates.
/// Faint contour lines behind the home screen's reading, drawn from the shape of the day's pressure.
struct IsobarContours: View {
    /// The day whose shape the lines take.
    let sparkline: PressureSparkline
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            let points = sparkline.recorded + sparkline.forecast.dropFirst()
            let step = size.height / Double(Self.count)
            for index in 0 ..< Self.count {
                let band = CGSize(width: size.width, height: step * (1.2 + 0.25 * Double(index)))
                let plot = SparklinePlot(size: band, times: sparkline.xDomain, pressures: sparkline.yDomain)
                let line = plot.line(through: points).offsetBy(dx: 0, dy: step * Double(index) - band.height / 2)
                context.stroke(line, with: .color(Color.front.opacity(opacity)), lineWidth: 1)
            }
        }
        .accessibilityHidden(true)
    }

    /// How many lines are drawn.
    private static let count = 6

    // Fainter on the light surface, where the blue stands out more against white.
    private var opacity: Double {
        colorScheme == .dark ? 0.16 : 0.09
    }
}

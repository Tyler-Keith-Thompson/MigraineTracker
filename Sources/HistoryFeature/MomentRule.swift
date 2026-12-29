import AllWeatherChart
import DesignSystem
import SwiftUI

// Solid, wider and in the text's shade, so it reads apart from the blue line and the dashed red
// migraines. A stroke rather than a rectangle, whose edges SwiftUI moves to whole pixels, so it stands
// where the chart's own marks at its time do.
/// The upright line at the moment selected on a history chart, over the chart's plot.
struct MomentRule: View {
    /// The plot, and where across it the moment stands.
    let plot: ChartPlot

    var body: some View {
        if let selection = plot.selection {
            Path { path in
                path.move(to: CGPoint(x: selection, y: plot.frame.minY))
                path.addLine(to: CGPoint(x: selection, y: plot.frame.maxY))
            }
            .stroke(Color.ink, lineWidth: 3)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

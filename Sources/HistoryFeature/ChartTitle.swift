import DesignSystem
import SwiftUI

/// A chart's title with, while the chart has something to explain, the button that explains it after the
/// words. At the accessibility text sizes the title is alone, and the header puts the button under it.
struct ChartTitle: View {
    /// The chart's title: "Weather, sea level", "All weather".
    let title: String
    /// The button that shows the chart's legend, or nil while there is nothing to explain.
    let legendButton: ChartLegendButton?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // The symbol's room beside the title; the button reaches past it, to its 44 points.
    @ScaledMetric(relativeTo: .body) private var symbolRoom: CGFloat = 28

    // Laid over the title's line rather than in it, whose height the 44 points would double, pushing what
    // follows down an iPhone's screen.
    var body: some View {
        let text = Text(title)
            .font(.bodyEmphasized)
            .foregroundStyle(Color.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
        if let legendButton, !dynamicTypeSize.isAccessibilitySize {
            text
                .padding(.trailing, symbolRoom)
                .overlay(alignment: .trailing) {
                    legendButton
                        .fixedSize()
                        .frame(width: symbolRoom)
                }
        } else {
            text
        }
    }
}

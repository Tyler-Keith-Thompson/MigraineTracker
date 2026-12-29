import DesignSystem
import SwiftUI

// In place, as the insights' method notes open: a popover or a sheet would cover the lines it explains.
/// The button (ⓘ) that shows how to read a chart, over its plot, until tapped again.
struct ChartLegendButton: View {
    /// Whether the legend shows.
    @Binding var isOpen: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            withAnimation(reduceMotion ? nil : .smooth) {
                isOpen.toggle()
            }
        } label: {
            Image(systemName: isOpen ? "info.circle.fill" : "info.circle")
        }
        .buttonStyle(.icon)
        .accessibilityLabel("How to read this chart")
        .accessibilityValue(isOpen ? "Shown" : "Hidden")
        .accessibilityHint(isOpen ? "Hides what the marks mean." : "Shows what the marks mean.")
        .accessibilityIdentifier("chartLegendButton")
    }
}

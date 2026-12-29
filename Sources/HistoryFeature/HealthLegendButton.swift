import DesignSystem
import SwiftUI

// In place, as the insights' method notes open: a popover or a sheet would cover the marks it explains.
/// The button (ⓘ) that shows how to read the sleep and heart rate variability on the chart of all the
/// weather, over the plot, until tapped again.
struct HealthLegendButton: View {
    /// What VoiceOver calls the button: "How to read sleep and heart rate variability".
    let label: String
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
        .accessibilityLabel(label)
        .accessibilityValue(isOpen ? "Shown" : "Hidden")
        .accessibilityHint(isOpen ? "Hides what the marks mean." : "Shows what the marks mean.")
        .accessibilityIdentifier("healthLegendButton")
    }
}

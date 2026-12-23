import DesignSystem
import SwiftUI

// A system Toggle in the front blue rather than a drawn row: the switch's own look says on and off by
// its position as well as its color, VoiceOver reads it as a switch with its value, and it grows with
// the text. The binding never sets the state itself: turning it on asks the system first, which the
// section runs.
/// The switch that turns the hunch notification on and off, its words in body text, full width.
struct HunchAlertRow: View {
    let isOn: Bool
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var minimumHeight: CGFloat = 44

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { _ in action() })) {
            Text(InsightsCopy.hunchAlertTitle)
                .font(.bodyRegular.weight(.semibold))
                .foregroundStyle(Color.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .tint(Color.front)
        .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .leading)
        .accessibilityLabel(InsightsCopy.hunchAlertTitle)
        .accessibilityIdentifier("hunchAlertSwitch")
    }
}

import DesignSystem
import SwiftUI

// Settings' SwitchRow, written again rather than shared: a screen module depending on another for one
// control would tie the two screens together, as the kind picker says of History's.
/// A large row that turns the hunch notification on and off: its state told by a filled checkmark,
/// bold text and a fill as well as by color, read by VoiceOver as a switch with its value.
struct HunchAlertRow: View {
    let isOn: Bool
    let action: () -> Void
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var rowHeight: CGFloat = 64
    @ScaledMetric(relativeTo: .title2) private var rowPadding: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: rowSpacing))
            : AnyLayout(HStackLayout(spacing: rowSpacing))
        Button(action: action) {
            layout {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.titleBold)
                    .accessibilityHidden(true)
                Text(InsightsCopy.hunchAlertTitle)
                    .font(isOn ? .title2Bold : .title2Regular)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(rowPadding)
            .frame(maxWidth: .infinity, minHeight: rowHeight, alignment: .leading)
            .foregroundStyle(isOn ? Color.selectedContent : Color.textPrimary)
            .background {
                if isOn {
                    shape.fill(Color.selectedFill)
                }
            }
            .overlay {
                shape.strokeBorder(isOn ? Color.selectedContent : Color.textSecondary, lineWidth: 2)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(InsightsCopy.hunchAlertTitle)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier("hunchAlertSwitch")
    }
}

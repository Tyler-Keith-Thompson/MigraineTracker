import DesignSystem
import SwiftUI

// A whole-width row in the screen's own style rather than a Toggle: as large a target as the unit
// rows, its state told by a filled checkmark, bold text and a fill as well as by color, where a
// switch is a small pill beside the words at the largest text sizes. VoiceOver reads it as a
// switch, with its value.
/// A large row that turns one setting on and off.
struct SwitchRow: View {
    let title: String
    let isOn: Bool
    /// The identifier the smoke test finds the row by.
    let identifier: String
    let action: () -> Void
    @ScaledMetric(relativeTo: .title2) private var rowSpacing: CGFloat = 12
    @ScaledMetric(relativeTo: .title2) private var rowHeight: CGFloat = 64
    @ScaledMetric(relativeTo: .title2) private var rowPadding: CGFloat = 16
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        Button(action: action) {
            rowLayout {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.titleBold)
                    .accessibilityHidden(true)
                Text(title)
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
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier(identifier)
    }

    // The checkmark beside the words, or above them at the accessibility sizes, as the unit rows.
    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: rowSpacing))
            : AnyLayout(HStackLayout(spacing: rowSpacing))
    }
}

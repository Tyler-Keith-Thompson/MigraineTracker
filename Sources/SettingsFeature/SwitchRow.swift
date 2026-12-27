import DesignSystem
import SwiftUI

// A whole-width row rather than a Toggle: the whole row is the target, as large as a choice, where a
// Toggle's target is its small pill beside the words at the largest text sizes. Its state is told by
// the switch's knob and fill as well as by color, and by the words under it that each section shows.
// VoiceOver reads it as a switch, with its value.
/// A large row that turns one setting on and off: its words, then a switch drawn beside them, or
/// under them at the accessibility sizes.
struct SwitchRow: View {
    let title: String
    let isOn: Bool
    /// The identifier the smoke test finds the row by.
    let identifier: String
    let action: () -> Void
    @ScaledSpacing(.betweenItems) private var spacing
    @ScaledSpacing(.betweenItems) private var padding
    @ScaledMetric(relativeTo: .body) private var minimumHeight: CGFloat = 44
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.choice, style: .continuous)
        Button(action: action) {
            rowLayout {
                Text(title)
                    .font(.bodyRegular)
                    .foregroundStyle(Color.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                SwitchGlyph(isOn: isOn)
            }
            .padding(padding)
            .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .leading)
            .background(shape.fill(Color.raised))
            .overlay(shape.strokeBorder(Color.inkMuted, lineWidth: 1))
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
        .accessibilityIdentifier(identifier)
    }

    // The switch beside the words, or under them at the accessibility sizes, where beside them would
    // squeeze the words into a narrow column.
    private var rowLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: spacing))
            : AnyLayout(HStackLayout(spacing: spacing))
    }
}

// Drawn rather than a Toggle's own, so it scales with the text and the row stays one button.
/// The switch a row draws: a track filled in `Color.front` with its knob at the trailing end when
/// on, outlined with its knob at the leading end when off.
private struct SwitchGlyph: View {
    let isOn: Bool
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 51
    @ScaledMetric(relativeTo: .body) private var height: CGFloat = 31
    @ScaledMetric(relativeTo: .body) private var inset: CGFloat = 2

    // Circular rather than continuous corners, as DesignSystem's capsule buttons have: continuous ones
    // at half the height flatten into straight ends, which the outline drew as square blocks.
    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            if isOn {
                Capsule(style: .circular).fill(Color.front)
            } else {
                Capsule(style: .circular).strokeBorder(Color.inkMuted, lineWidth: 2)
            }
            Circle()
                .fill(isOn ? Color.onFront : Color.inkMuted)
                .padding(inset)
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }
}

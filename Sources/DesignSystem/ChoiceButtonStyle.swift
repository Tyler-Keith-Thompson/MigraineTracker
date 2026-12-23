import SwiftUI

/// The style of one of a few choices, such as a trigger or a kind of pain: a rounded rectangle at
/// least 44 points tall, growing with the text, and as tall as it is given, so a row of choices held
/// to its tallest (`fixedSize(horizontal: false, vertical: true)`) draws them all one height.
///
/// One that is chosen differs by more than its color: a fill of `Color.frontTint`, its label and a
/// thicker outline in `Color.front`, and bold text; one that isn't is outlined thinly on a card's
/// color, its label in `Color.ink`. The view still says it is chosen to VoiceOver
/// (`accessibilityAddTraits(.isSelected)`).
public struct ChoiceButtonStyle: ButtonStyle {
    /// Whether this choice is the one chosen.
    let isSelected: Bool

    /// The style of a choice that is chosen, or not.
    ///
    /// - Parameter isSelected: Whether the choice is chosen.
    public init(isSelected: Bool) {
        self.isSelected = isSelected
    }

    public func makeBody(configuration: Configuration) -> some View {
        ChoiceButton(configuration: configuration, isSelected: isSelected)
    }
}

extension ButtonStyle where Self == ChoiceButtonStyle {
    /// The style of a choice that is chosen, or not.
    ///
    /// - Parameter isSelected: Whether the choice is chosen.
    public static func choice(isSelected: Bool) -> ChoiceButtonStyle { ChoiceButtonStyle(isSelected: isSelected) }
}

private struct ChoiceButton: View {
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool
    @ScaledMetric(relativeTo: .body) private var minimumHeight: CGFloat = 44
    @ScaledSpacing(.betweenItems) private var padding
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.choice, style: .continuous)
        configuration.label
            .font(isSelected ? .bodyEmphasized : .bodyRegular)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .foregroundStyle(isSelected ? Color.front : Color.ink)
            .padding(padding)
            .frame(maxWidth: .infinity, minHeight: minimumHeight, maxHeight: .infinity)
            .background(shape.fill(isSelected ? Color.frontTint : Color.raised))
            .overlay(shape.strokeBorder(isSelected ? Color.front : Color.inkMuted, lineWidth: isSelected ? 2 : 1))
            .contentShape(shape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
    }
}

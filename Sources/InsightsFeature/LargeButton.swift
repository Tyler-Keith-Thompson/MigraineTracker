import DesignSystem
import SwiftUI

// Full width and outlined, as the home screen's lesser actions are, so the whole width is the target;
// the primary one filled, so the action that keeps what is written stands out by more than color.
/// A large button of the hunches: outlined, filled for the main action, or red for a delete.
struct LargeButton: View {
    /// How the button looks.
    enum Style {
        /// Outlined, for a lesser action.
        case secondary
        /// Filled, for the action that keeps what is written.
        case primary
        /// Outlined in red, for an action that deletes.
        case destructive
    }

    let title: String
    var style = Style.secondary
    /// What VoiceOver calls it, when that isn't its title: "Lower" for "−".
    var spokenTitle: String?
    var hint = ""
    let action: () -> Void
    // Over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    private let padding: CGFloat = 8

    var body: some View {
        if style == .primary {
            // The prominent style draws its label in white, which the text color must not override.
            Button(action: action) {
                label.frame(maxWidth: .infinity, minHeight: buttonHeight)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.actionPrimary)
            .accessibilityLabel(spokenTitle ?? title)
            .accessibilityHint(hint)
        } else {
            let shape = RoundedRectangle(cornerRadius: cornerRadius)
            Button(action: action) {
                label
                    .frame(maxWidth: .infinity, minHeight: buttonHeight)
                    .foregroundStyle(style == .destructive ? Color.actionDestructive : Color.actionSecondary)
                    .overlay {
                        shape.strokeBorder(style == .destructive ? Color.actionDestructive : Color.actionSecondary, lineWidth: 2)
                    }
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spokenTitle ?? title)
            .accessibilityHint(hint)
        }
    }

    private var label: some View {
        Text(title)
            .font(.title2Bold)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(padding)
    }
}

/// A large button that picks one of a few choices: bold, filled and marked "selected" when chosen,
/// so it differs by more than its color, as the kind picker's.
struct ChoiceButton: View {
    let title: String
    let isSelected: Bool
    var hint = ""
    let action: () -> Void
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    private let padding: CGFloat = 8

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        Button(action: action) {
            Text(title)
                .font(isSelected ? .title2Bold : .title2Regular)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(padding)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
                .foregroundStyle(isSelected ? Color.selectedContent : Color.textSecondary)
                .background {
                    if isSelected {
                        shape.fill(Color.selectedFill)
                    }
                }
                .overlay {
                    shape.strokeBorder(isSelected ? Color.selectedContent : Color.textSecondary, lineWidth: 1)
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(hint)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

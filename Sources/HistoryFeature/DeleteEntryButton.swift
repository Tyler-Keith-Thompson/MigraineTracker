import DesignSystem
import SwiftUI

// A button of its own on every row rather than a swipe, which a person who doesn't know the gesture
// would never find; outlined rather than filled, so a list of them doesn't shout.
/// The button in a row of the history's list that asks to delete its entry.
struct DeleteEntryButton: View {
    /// What VoiceOver reads, naming the entry.
    let label: String
    /// What VoiceOver adds while the button is off, or nothing.
    let hint: String
    /// Whether the button is off.
    let isOff: Bool
    /// What a tap does.
    let action: () -> Void
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    // Over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        Button(action: action) {
            Text("Delete")
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
                .foregroundStyle(Color.actionDestructive)
                .overlay {
                    shape.strokeBorder(Color.actionDestructive, lineWidth: 2)
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(isOff)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
        .accessibilityIdentifier("deleteMigraine")
    }
}

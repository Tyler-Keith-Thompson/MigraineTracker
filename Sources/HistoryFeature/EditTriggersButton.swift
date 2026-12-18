import DesignSystem
import SwiftUI

/// The button in a row of the history's list that opens the toggles for what came before its entry,
/// or closes them.
///
/// Outlined and full width, like Delete, so a list of them doesn't shout; the whole width is the
/// target.
struct EditTriggersButton: View {
    /// What the button reads: "Add what came before it", "Edit what came before it" or "Done".
    let title: String
    /// What VoiceOver reads, naming the entry, as the buttons are read apart from their rows.
    let label: String
    /// Whether a save of triggers is running, which turns the button off.
    let isBusy: Bool
    /// What a tap does.
    let action: () -> Void
    @ScaledMetric(relativeTo: .title2) private var cornerRadius: CGFloat = 16
    // Over the 44-point minimum target at every text size, and growing with the text.
    @ScaledMetric(relativeTo: .title2) private var buttonHeight: CGFloat = 56

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        Button(action: action) {
            Text(title)
                .font(.title2Bold)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: buttonHeight)
                .foregroundStyle(Color.actionSecondary)
                .overlay {
                    shape.strokeBorder(Color.actionSecondary, lineWidth: 2)
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel(label)
        .accessibilityIdentifier("editTriggers")
    }
}

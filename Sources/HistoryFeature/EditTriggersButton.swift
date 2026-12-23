import DesignSystem
import SwiftUI

/// The button in a row of the history's list that opens the toggles for what came before its entry,
/// or closes them.
///
/// The words alone at the leading edge (`TextButtonStyle`), beside Delete, so a list of them doesn't
/// shout; the width Delete leaves is the target.
struct EditTriggersButton: View {
    /// What the button reads: "Add what came before it", "Edit what came before it" or "Done".
    let title: String
    /// What VoiceOver reads, naming the entry, as the buttons are read apart from their rows.
    let label: String
    /// Whether a save of triggers is running, which turns the button off.
    let isBusy: Bool
    /// What a tap does.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
        }
        .buttonStyle(.leadingText)
        .disabled(isBusy)
        .accessibilityLabel(label)
        .accessibilityIdentifier("editTriggers")
    }
}

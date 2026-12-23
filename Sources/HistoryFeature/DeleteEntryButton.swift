import DesignSystem
import SwiftUI

// A button of its own on every row rather than a swipe, which a person who doesn't know the gesture
// would never find; its words alone (DestructiveTextButtonStyle) rather than an outlined capsule, so a
// list of them doesn't shout.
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

    var body: some View {
        Button(action: action) {
            Text("Delete")
        }
        .buttonStyle(.destructiveText)
        .disabled(isOff)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
        .accessibilityIdentifier("deleteMigraine")
    }
}

import DesignSystem
import SwiftUI

/// A button in a row of the history's list that opens a sheet to change its entry: "Change time"
/// or "Change kind".
///
/// The words alone (`TextButtonStyle`), as wide as they are, as the row's other buttons' words are,
/// so a list of them doesn't shout.
struct ChangeEntryButton: View {
    /// What the button reads.
    let title: String
    /// What VoiceOver reads, naming the entry, as the buttons are read apart from their rows.
    let label: String
    /// What VoiceOver adds: what the sheet asks.
    let hint: String
    /// What tests find the button by.
    let identifier: String
    /// Whether the button is off: while the entry is being saved, removed or changed.
    let isOff: Bool
    /// What a tap does.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
        }
        .buttonStyle(.leadingText)
        // As wide as its words, so the pair sits together at the leading edge rather than each taking
        // half a wide row, which on an iPad left Change kind in the middle of nowhere.
        .fixedSize(horizontal: true, vertical: false)
        .disabled(isOff)
        .accessibilityLabel(label)
        .accessibilityHint(hint)
        .accessibilityIdentifier(identifier)
    }
}

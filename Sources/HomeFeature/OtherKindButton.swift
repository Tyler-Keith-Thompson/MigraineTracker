import DesignSystem
import SwiftUI

// Words alone under the filled one-tap button, so that one stays the button that stands out; the
// whole row is the target. Off with the large button, as what it opens logs the same way.
/// The full-width "Log another kind of pain" button, which opens the panel that asks which kind.
/// Off while an entry is being saved or removed.
///
/// Held to one line, it says "Other pain" where the words don't fit, and VoiceOver still says "Log
/// another kind of pain"; Voice Control takes either.
struct OtherKindButton: View {
    /// Whether the words keep to one line, rather than taking as many as they need.
    let isOnOneLine: Bool
    /// Whether an entry is being saved or removed.
    let isBusy: Bool
    /// Opens the panel for another kind.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isOnOneLine {
                ViewThatFits(in: .horizontal) {
                    Text("Log another kind of pain")
                    Text("Other pain")
                }
            } else {
                Text("Log another kind of pain")
            }
        }
        .buttonStyle(.text)
        .disabled(isBusy)
        .accessibilityLabel("Log another kind of pain")
        .accessibilityInputLabels(["Log another kind of pain", "Other pain"])
        .accessibilityHint("Asks which kind, then logs it starting now.")
        .accessibilityIdentifier("logOtherKind")
    }
}

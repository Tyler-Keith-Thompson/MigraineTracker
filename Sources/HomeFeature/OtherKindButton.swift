import DesignSystem
import SwiftUI

// Words alone under the filled one-tap button, so that one stays the button that stands out; the
// whole row is the target. Off with the large button, as what it opens logs the same way.
/// The full-width "Log another kind of pain" button, which opens the panel that asks which kind.
/// Off while an entry is being saved or removed.
struct OtherKindButton: View {
    /// Whether an entry is being saved or removed.
    let isBusy: Bool
    /// Opens the panel for another kind.
    let action: () -> Void

    var body: some View {
        Button("Log another kind of pain", action: action)
            .buttonStyle(.text)
            .disabled(isBusy)
            .accessibilityLabel("Log another kind of pain")
            .accessibilityHint("Asks which kind, then logs it starting now.")
            .accessibilityIdentifier("logOtherKind")
    }
}

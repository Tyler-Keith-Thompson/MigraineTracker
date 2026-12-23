import DesignSystem
import MigraineLog
import SwiftUI

/// The large button pinned to the bottom of the home screen that logs the person's main kind of pain
/// with one tap: "I have a migraine", "I have joint pain". Off while an entry is being saved or
/// removed.
struct MainKindButton: View {
    /// The kind the button logs.
    let mainKind: PainKind
    /// Whether an entry is being saved or removed.
    let isBusy: Bool
    /// Logs the main kind.
    let action: () -> Void

    var body: some View {
        Button(mainKind.firstPerson, action: action)
            .buttonStyle(.primary)
            .disabled(isBusy)
            .accessibilityLabel(mainKind.firstPerson)
            .accessibilityHint("Logs it, starting now.")
            .accessibilityIdentifier("logMigraine")
    }
}

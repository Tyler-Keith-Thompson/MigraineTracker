import DesignSystem
import MigraineLog
import SwiftUI

/// The large button pinned to the bottom of the home screen that logs the person's main kind of pain
/// with one tap: "I have a migraine", "I have joint pain". Off while an entry is being saved or
/// removed.
///
/// Once a tap on it logged an entry, and while Undo can take that entry back, the button itself says
/// so, where the person's finger is: a check mark and "Logged at 3:44 PM" (the words alone at the
/// accessibility text sizes, where they need the button's whole width), clear to read but off, so taps
/// right after the first log nothing more.
struct MainKindButton: View {
    /// What the button says once it logged an entry.
    struct Confirmation {
        /// What it shows: "Logged at 3:44 PM", short, as the card at the top names the kind.
        let words: String
        /// What VoiceOver says: "Migraine logged at 3:44 PM".
        let accessibilityLabel: String
    }

    /// The kind the button logs.
    let mainKind: PainKind
    /// What the button says in place of its offer, or `nil` while it offers to log.
    let confirmation: Confirmation?
    /// Whether an entry is being saved or removed.
    let isBusy: Bool
    /// Logs the main kind.
    let action: () -> Void
    @ScaledSpacing(.betweenItems) private var itemSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Spelled out, as the private spacing would make the memberwise one private.
    init(mainKind: PainKind, confirmation: Confirmation?, isBusy: Bool, action: @escaping () -> Void) {
        self.mainKind = mainKind
        self.confirmation = confirmation
        self.isBusy = isBusy
        self.action = action
    }

    // One button whose label and look change, rather than a button or a label: VoiceOver's focus is
    // on it when the tap is answered, and would be lost with a button that went away.
    var body: some View {
        Button(action: action) {
            HStack(spacing: itemSpacing) {
                if confirmation != nil, !dynamicTypeSize.isAccessibilitySize {
                    Image(systemName: "checkmark")
                        .accessibilityHidden(true)
                }
                Text(confirmation?.words ?? mainKind.firstPerson)
            }
        }
        .buttonStyle(.primary(isConfirming: confirmation != nil))
        .disabled(isBusy || confirmation != nil)
        .accessibilityLabel(confirmation?.accessibilityLabel ?? mainKind.firstPerson)
        .accessibilityHint(confirmation == nil ? "Logs it, starting now." : "")
        .accessibilityIdentifier("logMigraine")
    }
}

import DesignSystem
import MigraineLog
import PainKindFeature
import SwiftUI

// A sheet, as the start's is: the person asked for it, so covering the list costs nothing, and the
// same large buttons Home logs another kind with, so a kind reads the same in both places.
/// The sheet that changes what kind of pain an entry in "Your log" was: the kinds, its own shown
/// chosen, where joint pain is, and a name for another kind.
struct EntryKindSheet: View {
    /// The entry whose kind changes.
    let entry: MigraineEntry
    /// What the panel asks, and the name typed for another kind.
    @Binding var choice: PainKindPicker.Choice
    /// Whether the change is being saved, which turns every button off.
    let isSaving: Bool
    /// Keeps the kind picked.
    let pick: (PainKind) -> Void
    /// Closes the sheet and leaves the kind as it was.
    let cancel: () -> Void

    var body: some View {
        ScrollView {
            PainKindPicker(choice: $choice, current: entry.kind, purpose: .changing, isBusy: isSaving, pick: pick, cancel: cancel)
                .padding(Spacing.margin)
        }
        .background(Color.surface)
        .presentationDetents([.medium, .large])
        // Swiping it away cancels, but not while the change is being saved.
        .interactiveDismissDisabled(isSaving)
    }
}

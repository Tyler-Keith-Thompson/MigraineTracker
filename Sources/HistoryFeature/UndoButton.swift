import DesignSystem
import SwiftUI

// The home screen has a button of its own like this one. Written again rather than shared: each
// screen's button says which migraine it takes back in words of its own.
/// The history screen's Undo button, which removes the migraine just added.
///
/// Outlined (`SecondaryButtonStyle`), so it reads as lesser than the button that added the
/// migraine. The whole width is the target.
struct UndoButton: View {
    /// What a tap does.
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("Undo")
        }
        .buttonStyle(.compact)
        .accessibilityLabel("Undo the migraine just added")
        .accessibilityIdentifier("undoAddedMigraine")
    }
}

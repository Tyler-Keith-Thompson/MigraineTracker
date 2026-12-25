import DesignSystem
import MigraineLog
import SwiftUI

/// The home screen's Undo button, which removes the entry just logged.
///
/// Outlined and as wide as its word rather than filled, so it reads as lesser than the button that
/// logs with one tap, pinned to the bottom of the screen.
struct UndoButton: View {
    /// The kind of pain the entry Undo removes is, which VoiceOver names.
    let kind: PainKind
    /// What a tap does.
    let action: () -> Void

    var body: some View {
        Button("Undo", action: action)
            .buttonStyle(.compact)
            .accessibilityLabel("Undo the \(kind.name) just logged")
            .accessibilityIdentifier("undoMigraine")
    }
}

import MigraineLog
import SwiftUI

/// The button that takes back the entry just logged.
struct WatchUndoButton: View {
    /// The kind of pain logged, which VoiceOver names.
    let kind: PainKind
    /// Takes the entry back.
    let undo: () -> Void
    @WatchScaledMinimum(44, relativeTo: .title3) private var minimumHeight
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Spelled out, as the private height would make the memberwise one private.
    init(kind: PainKind, undo: @escaping () -> Void) {
        self.kind = kind
        self.undo = undo
    }

    var body: some View {
        Button(action: undo) {
            // No taller than the target needs at the largest sizes, where its one word leaves the
            // room to what was logged above it.
            Text("Undo")
                .font(.watchAction)
                .frame(maxWidth: .infinity, minHeight: dynamicTypeSize.isAccessibilitySize ? 44 : minimumHeight)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Undo the \(kind.name) just logged")
        .accessibilityIdentifier("undoMigraine")
    }
}

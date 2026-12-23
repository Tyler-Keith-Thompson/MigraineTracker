import DesignSystem
import MigraineLog
import MigraineLogging
import SwiftUI

/// What the history screen says after a migraine is added at a moment on its charts, in large type:
/// when it started, that it wasn't saved, or that Undo removed it or couldn't; with Undo under the
/// words for ten seconds after it is added.
struct AddedMigraineAnswer: View {
    /// Where adding the migraine stands.
    let state: MigraineLogState
    /// The words for the state, or nil when it says nothing.
    let words: String?
    /// Removes the migraine just added.
    let undo: () -> Void
    @ScaledSpacing(.betweenItems) private var spacing

    // A card, as Home's words after a tap are: what was just done, and Undo for it.
    var body: some View {
        if let words {
            Card {
                VStack(alignment: .leading, spacing: spacing) {
                    Text(words)
                        .font(.sectionHeading)
                        .foregroundStyle(Color.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("addedMigraine")
                        // A sentence, held to the width a line reads well at while the card spans
                        // the screen's.
                        .leadingReadableWidth()
                    if state.undoable != nil {
                        UndoButton(action: undo)
                            .disabled(state.isBusy)
                    }
                }
            }
        }
    }
}

extension MigraineLogState {
    /// What the history screen says about a migraine added in this state, its start written with
    /// `style`, or nil when it says nothing.
    func additionWords(_ style: Date.FormatStyle) -> String? {
        switch self {
        case .ready, .saving:
            nil
        case .logged(let entry), .kept(let entry), .removing(let entry):
            "\(entry.kind.title) added for \(entry.start.formatted(style))"
        case .failed(let entry):
            "That \(entry.kind.name) wasn't saved. Try again."
        case .removed(let entry):
            "\(entry.kind.title) removed"
        case .notRemoved(let entry):
            "That \(entry.kind.name) wasn't removed. You can delete it in your log."
        }
    }
}

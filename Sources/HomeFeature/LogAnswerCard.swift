import DesignSystem
import MigraineLog
import SwiftUI

/// What the home screen says after a tap that logs or takes back an entry, in a card at the top of
/// what scrolls: the words, with a check mark once an entry is logged, and Undo under them while it
/// can take the entry back.
struct LogAnswerCard: View {
    /// What the screen says: "Migraine logged at 3:44 PM".
    let words: String
    /// Whether the words say an entry was logged, which the check mark marks.
    let isLogged: Bool
    /// The entry Undo takes back, or `nil` while there is none to.
    let undoable: MigraineEntry?
    /// Whether an entry is being saved or removed, which holds Undo off.
    let isBusy: Bool
    /// Takes `entry` back.
    let undo: (MigraineEntry) -> Void
    @ScaledSpacing(.betweenItems) private var itemSpacing
    @ScaledSpacing(.withinItem) private var lineSpacing

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: itemSpacing) {
                HStack(alignment: .firstTextBaseline, spacing: lineSpacing) {
                    if isLogged {
                        LoggedCheckMark()
                    }
                    Text(words)
                        .font(.sectionHeading)
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("migraineLog")
                }
                if let undoable {
                    UndoButton(kind: undoable.kind) { undo(undoable) }
                        .disabled(isBusy)
                }
            }
        }
    }
}

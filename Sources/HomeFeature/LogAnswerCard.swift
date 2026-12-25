import DesignSystem
import MigraineLog
import MigraineLogging
import SwiftUI

/// What the home screen says after a tap that logs or takes back an entry, in a card at the top of
/// what scrolls: the words, a check mark once an entry is logged, and Undo under them while it can
/// take the entry back. Where Undo is pinned at the accessibility text sizes (`PinnedCompanion`), the
/// card holds the words alone; at those sizes in a compact height the mark is over them, and at the
/// standard sizes beside them.
struct LogAnswerCard: View {
    /// What the screen says: "Migraine logged at 3:44 PM".
    let words: String
    /// Where logging stands, which the words say.
    let logState: MigraineLogState
    /// What is pinned with the main button, which leaves the check mark and Undo here or doesn't.
    let companion: PinnedCompanion
    /// Whether an entry is being saved or removed, which holds Undo off.
    let isBusy: Bool
    /// Takes `entry` back.
    let undo: (MigraineEntry) -> Void
    @ScaledSpacing(.betweenItems) private var itemSpacing
    @ScaledSpacing(.withinItem) private var lineSpacing
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: itemSpacing) {
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: lineSpacing))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: lineSpacing))
                layout {
                    if logState.isLogged, companion.leavesRoomForCheckMark {
                        LoggedCheckMark()
                    }
                    Text(words)
                        .font(.sectionHeading)
                        .foregroundStyle(Color.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("migraineLog")
                }
                if !companion.isUndo, let undoable = logState.undoable {
                    UndoButton(kind: undoable.kind) { undo(undoable) }
                        .disabled(isBusy)
                }
            }
        }
    }
}

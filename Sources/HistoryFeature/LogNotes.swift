import MigraineLogging
import SwiftUI

// One type over the three states rather than a fourth state holding what the log says: each already
// has a case for how its last action ended, which its row and its tests read, and a state of the
// words beside it could disagree with them.
/// What "Your log" says of the last thing the person did in it, across the states that say it: a
/// change of an entry's start or kind, a deletion, and the triggers of the entry whose toggles are
/// open, or couldn't be opened. The log confirms one at a time, so whatever does something in the log puts the last away.
@MainActor
struct LogNotes {
    /// Where a change to an entry stands.
    @Binding var change: EntryChange
    /// Where deleting an entry stands.
    @Binding var deletion: HistoryView.Deletion
    /// Which entry's triggers are offered, and where.
    @Binding var editing: TriggerEditing

    /// Puts away what the log says of the last action, done or failed, as the person starts another.
    func putAway() {
        putAwayConfirmations()
        if change.failed != nil {
            change = .closed
        }
        if deletion.failed != nil {
            deletion = .idle
        }
        if editing.failed != nil {
            editing = .closed
        }
    }

    // Failures stay: another action's end, or opening the log, isn't the person moving on from them,
    // and History shows a failed deletion too.
    /// Puts away that something was done, as another action ends or the log opens again.
    func putAwayConfirmations() {
        if case .saved = change {
            change = .closed
        }
        if case .deleted = deletion {
            deletion = .idle
        }
        if case .listed(.changed(let entry)) = editing {
            editing = .listed(.saved(entry))
        }
    }
}

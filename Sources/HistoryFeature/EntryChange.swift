import Afluent
import Foundation
import MigraineLog
import PainKindFeature

// One for the screen rather than one per row: one sheet shows at a time, and a second change of the
// same entry started from the list's copy before the first landed would undo it.
/// Where a change to an entry in "Your log" stands: nothing asked, a sheet open over it, the change
/// being saved, a change saved, or one that wasn't.
enum EntryChange: Hashable {
    /// No change asked for.
    case closed
    /// The sheet is open, at what it shows.
    case choosing(Sheet)
    /// The sheet's change is being saved as `changed`; the sheet stays, its buttons off.
    case saving(Sheet, changed: MigraineEntry)
    /// The change the sheet asked for was saved, and the entry is now `changed`; the log says so.
    case saved(Sheet, changed: MigraineEntry)
    /// The change to `entry` wasn't saved; it is as it was.
    case failed(MigraineEntry)

    /// What a sheet that changes an entry shows.
    enum Sheet: Hashable {
        /// The wheel of `entry`'s start, at `start`.
        case start(MigraineEntry, Date)
        /// The kinds of pain for `entry`, at the step `choice` holds.
        case kind(MigraineEntry, PainKindPicker.Choice)

        /// The entry the sheet changes, as the list read it.
        var entry: MigraineEntry {
            switch self {
            case .start(let entry, _), .kind(let entry, _): entry
            }
        }

        /// The work that keeps `changed`, this sheet's change of ``entry``, in `log`.
        func saving(_ changed: MigraineEntry, in log: MigraineLogStore) -> any AsynchronousUnitOfWork<Void> {
            switch self {
            case .start(let entry, _): log.updateStart(of: entry, to: changed.start)
            case .kind(let entry, _): log.updateKind(of: entry, to: changed.kind)
            }
        }
    }

    /// The sheet that shows, while choosing and while saving, or nil.
    var sheet: Sheet? {
        switch self {
        case .choosing(let sheet), .saving(let sheet, _): sheet
        case .closed, .saved, .failed: nil
        }
    }

    /// Whether a change is being saved.
    var isSaving: Bool {
        if case .saving = self { true } else { false }
    }

    /// The entry the last change ended over, as the log holds it, or nil while the log says nothing of one.
    var ended: MigraineEntry? {
        switch self {
        case .saved(_, let changed): changed
        case .failed(let entry): entry
        case .closed, .choosing, .saving: nil
        }
    }

    /// The entry whose change wasn't saved, or nil.
    var failed: MigraineEntry? {
        if case .failed(let entry) = self { entry } else { nil }
    }
}

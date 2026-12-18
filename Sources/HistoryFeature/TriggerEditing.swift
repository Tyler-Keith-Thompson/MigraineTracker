import MigraineLog
import MigraineLogging

// One for the screen rather than one per row and one for the migraine added: two grids over one
// entry would each save from what it last read, and a tap in one would undo a tap in the other.
/// Which entry's triggers the history screen offers, and where: under the migraine just added at a
/// moment, in the row of an entry in the list once the log's copy of it is read, or nowhere.
enum TriggerEditing: Hashable {
    /// No triggers are offered.
    case closed
    /// The row of the entry, as the list read it, asked for its triggers; the log's copy of it is
    /// being read, which the toggles start from.
    case opening(MigraineEntry)
    /// The triggers of the migraine just added, under the words about it.
    case added(TriggerSelection)
    /// The triggers of an entry in the list, in its row.
    case listed(TriggerSelection)

    /// Where the triggers offered stand, or nil while none are.
    var selection: TriggerSelection? {
        switch self {
        case .closed, .opening: nil
        case .added(let selection), .listed(let selection): selection
        }
    }

    /// This editing, in the same place, with `selection` in place of its own; one that holds no
    /// selection stays as it is.
    func replacing(with selection: TriggerSelection) -> TriggerEditing {
        switch self {
        case .closed, .opening: self
        case .added: .added(selection)
        case .listed: .listed(selection)
        }
    }

    /// Whether the list offers the triggers of the entry with identifier `id` in its row, or is
    /// reading them to.
    func lists(_ id: MigraineEntry.ID) -> Bool {
        switch self {
        case .opening(let entry): entry.id == id
        case .listed(let selection): selection.entry.id == id
        case .closed, .added: false
        }
    }

    /// Whether the triggers offered are being saved.
    var isSaving: Bool {
        selection?.isSaving ?? false
    }
}

import MigraineLog

// Its own file, so the screen's stays short; the screen alone uses them.
extension HistoryView {
    /// What the screen shows: a case for each state it can be in.
    enum ViewState: Equatable {
        /// Nothing yet, while the log is read.
        case loading
        /// The log holds no migraine.
        case empty
        /// The migraines the log holds, newest first.
        case entries([MigraineEntry])
        /// The log couldn't be read.
        case failed
    }
}

extension HistoryView {
    /// What VoiceOver's focus returns to when the dialog closes.
    enum Focus: Hashable {
        /// The header of the list of migraines.
        case header
        /// The Delete button of the migraine with this identifier.
        case deleteButton(MigraineEntry.ID)
    }
}

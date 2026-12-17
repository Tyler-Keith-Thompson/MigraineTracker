import MigraineLog

// Its own file, so the screen's stays short; the screen alone uses it.
extension HistoryView {
    /// Where deleting a migraine stands.
    enum Deletion: Hashable {
        /// Nothing being deleted; the Delete buttons are on.
        case idle
        /// The person tapped Delete on the entry and is being asked whether to delete it.
        case confirming(MigraineEntry)
        /// The entry is being removed; the Delete buttons are off.
        case deleting(MigraineEntry)
        /// The last entry the person confirmed couldn't be removed; the screen says so.
        case failed

        /// The entry the person is being asked about, or nil when nothing is asked.
        var confirming: MigraineEntry? {
            if case .confirming(let entry) = self { entry } else { nil }
        }

        /// Whether an entry is being removed.
        var isDeleting: Bool {
            if case .deleting = self { true } else { false }
        }
    }
}

import Foundation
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

        // From the list rather than a read of their own, so a migraine deleted from the list leaves
        // the charts with it. Unknown rather than none while the log is read or after it failed, so
        // the charts don't claim a period free of migraines they couldn't see.
        /// When each entry the list holds started, or nil while the log isn't read.
        var migraineStarts: [Date]? {
            knownEntries?.map(\.start)
        }

        /// The entries the list holds, or nil while the log isn't read.
        var knownEntries: [MigraineEntry]? {
            switch self {
            case .entries(let entries): entries
            case .empty: []
            case .loading, .failed: nil
            }
        }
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

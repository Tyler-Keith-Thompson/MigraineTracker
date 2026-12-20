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
        // The categories rather than nothing, so the words while it can't be read still name the
        // kind the person picked, or pain in general once they had logged another kind.
        /// The log couldn't be read; it held these categories when it was last read, none if never.
        case failed([PainKind.Category])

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

        /// The categories of pain the log holds, in the order they sort in; none while it isn't
        /// read.
        var categories: [PainKind.Category] {
            PainKind.Category.present(in: knownEntries ?? [])
        }

        /// The categories of pain the log held when it was last read, in the order they sort in:
        /// those it holds, or those it held before a read failed; none while it was never read.
        var lastReadCategories: [PainKind.Category] {
            if case .failed(let categories) = self { categories } else { categories }
        }

        // From the list rather than the categories, since another entry of the removed one's kind
        // keeps it.
        /// The categories the log held when it was last read, less those only `removed` held, as a
        /// read after its removal would find them; ``lastReadCategories`` when nothing was removed.
        func lastReadCategories(removing removed: MigraineEntry?) -> [PainKind.Category] {
            guard let removed, let entries = knownEntries else { return lastReadCategories }
            return PainKind.Category.present(in: entries.filter { $0.id != removed.id })
        }

        /// Whether the log held any kind other than a migraine when it was last read, when the marks,
        /// the readout and the list tell kinds apart and the words name pain in general.
        var holdsOtherKinds: Bool {
            lastReadCategories.contains { $0 != PainKind.migraine.category }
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

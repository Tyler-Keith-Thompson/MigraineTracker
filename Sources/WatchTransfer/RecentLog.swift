import Foundation
import MigraineLog

/// What was logged on the watch in the last two hours and not taken back, and the last entry that couldn't
/// be saved: what the Smart Stack's log button shows, and what another request may repeat.
public struct RecentLog: Sendable, Hashable {
    /// The entries, in the order they were logged.
    package var entries: [MigraineEntry]
    /// The last entry that couldn't be saved, or `nil` once one of its kind was.
    package var unsaved: MigraineEntry?

    /// A record of `entries`, and of the last one that couldn't be saved.
    package init(entries: [MigraineEntry] = [], unsaved: MigraineEntry? = nil) {
        self.entries = entries
        self.unsaved = unsaved
    }

    /// The entry with the latest start that a request for `kind` at `now` probably repeats, or `nil`.
    ///
    /// - Parameters:
    ///   - kind: The kind of pain asked to be logged.
    ///   - now: When the person asked.
    package func newestRepeat(of kind: PainKind, at now: Date) -> MigraineEntry? {
        entries
            .filter { $0.isProbablyRepeated(by: kind, at: now) }
            .max { $0.start < $1.start }
    }

    // As long as an entry counts as repeated: past that the person has moved on, and the words would only
    // puzzle them.
    /// Whether the last try to log `kind` failed no more than two hours from `now`.
    ///
    /// - Parameters:
    ///   - kind: The kind of pain asked to be logged.
    ///   - now: When the record is read.
    package func isUnsaved(_ kind: PainKind, at now: Date) -> Bool {
        unsaved?.isProbablyRepeated(by: kind, at: now) ?? false
    }
}

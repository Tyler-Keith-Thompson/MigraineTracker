import Foundation

/// What a record holds, opened.
struct OpenedEntry {
    /// The identifier of the entry, or of the one deleted.
    let id: UUID
    /// The entry, or nil when the record holds its tombstone.
    let entry: MigraineEntry?
    /// What the last writer wins by.
    let version: EntryVersion
}

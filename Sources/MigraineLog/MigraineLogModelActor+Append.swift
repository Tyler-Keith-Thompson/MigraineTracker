import Foundation

extension MigraineLogModelActor {
    // Found as a removal finds its entry, among the records filed in the hour the entry started in,
    // as the identifier is sealed. A removal throws when a record there won't open; this passes it
    // over, and answers false when the hour can't be read at all, as the caller then keeps the entry:
    // a copy can be deleted, while an entry the person logged and the log refused is gone.
    // Apart from the actor's own file, whose planted bugs count the occurrences of what it holds.
    /// Whether a record filed in the hour `entry` started in holds the identifier of `entry`, as an
    /// entry, whatever changed in it since, or as the tombstone of one removed.
    ///
    /// - Parameter entry: The entry to look for, with the start it was made with.
    /// - Returns: Whether one does; a record that can't be opened doesn't count.
    func holds(_ entry: MigraineEntry) -> Bool {
        let hour = SealedMigraineEntry.hour(of: entry.start)
        let filed = (try? records(filedFrom: hour, through: hour)) ?? []
        return filed.contains { record in
            (try? record.opened(with: key(of: record)).id) == entry.id
        }
    }
}

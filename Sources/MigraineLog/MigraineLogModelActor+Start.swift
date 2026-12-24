import Foundation

extension MigraineLogModelActor {
    // Found as a trigger change finds its entry, among the records filed in the hour the entry
    // started in, and for the same reasons. Each record is filed again in the hour of its new start,
    // in place under its own name, so the person's other devices take the move as a change of the
    // record rather than a removal and a new entry. What else the entry holds is taken from the
    // record, not from the entry passed. Apart from the actor's own file, whose planted bugs count
    // the occurrences of what it holds.
    /// Puts `start` in place of the start of every kept entry with the identifier of `entry`,
    /// looking among those filed in the hour `entry` started in, files each in the hour of `start`,
    /// and keeps everything else they hold.
    ///
    /// - Parameters:
    ///   - entry: The entry to change, with the start it was kept with.
    ///   - start: When it started.
    /// - Throws: ``MigraineLogError/entryNotFound`` when no entry filed in that hour has its
    ///   identifier, ``MigraineLogError/cannotFetch`` when the store can't be read,
    ///   ``MigraineLogError/wrongDataKey`` or ``MigraineLogError/damagedEntry`` when an entry in that
    ///   hour won't open, or ``MigraineLogError/cannotSave`` when the store can't be written; nothing
    ///   changes then.
    func updateStart(of entry: MigraineEntry, to start: Date) throws(MigraineLogError) {
        let hour = SealedMigraineEntry.hour(of: entry.start)
        // Every record is opened before any changes, so one that won't open leaves no change
        // pending for the next save to write.
        var kept: [(record: SealedMigraineEntry, entry: MigraineEntry)] = []
        for record in try records(filedFrom: hour, through: hour) {
            if let opened = try record.entry(openedWith: key(of: record)), opened.id == entry.id {
                kept.append((record, opened))
            }
        }
        guard !kept.isEmpty else { throw .entryNotFound }
        do {
            // Changed now, as it travels to the person's other devices, where the last change wins.
            let changed = Date()
            for (record, opened) in kept {
                try record.reseal(opened.replacingStart(with: start), modified: changed, with: key(of: record))
            }
            try save()
        } catch {
            // A record already sealed again would otherwise go out with the next save.
            modelContext.rollback()
            throw error
        }
    }
}

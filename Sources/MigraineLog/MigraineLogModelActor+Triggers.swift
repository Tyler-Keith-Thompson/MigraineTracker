import Foundation

extension MigraineLogModelActor {
    // Found as a removal finds its entry, among the records filed in the hour the entry started in,
    // and for the same reasons: every copy changes, as an entry appended twice is one migraine kept
    // twice, and a record in that hour that won't open throws, as it may be the very entry asked
    // for. What else the entry holds is taken from the record, not from the entry passed, so a caller
    // holding an older copy changes nothing but the triggers. Apart from the actor's own file, whose
    // planted bugs count the occurrences of what it holds.
    /// Puts `triggers` in place of those of every kept entry with the identifier of `entry`, looking
    /// among those filed in the hour `entry` started in, and keeps everything else they hold.
    ///
    /// - Parameters:
    ///   - entry: The entry to change, with the start it was kept with.
    ///   - triggers: What came before it.
    /// - Throws: ``MigraineLogError/entryNotFound`` when no entry filed in that hour has its
    ///   identifier, ``MigraineLogError/cannotFetch`` when the store can't be read,
    ///   ``MigraineLogError/wrongDataKey`` or ``MigraineLogError/damagedEntry`` when an entry in that
    ///   hour won't open, or ``MigraineLogError/cannotSave`` when the store can't be written; nothing
    ///   changes then.
    func updateTriggers(of entry: MigraineEntry, to triggers: Triggers) throws(MigraineLogError) {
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
            // Each sealed again under the key it names, which it goes on naming; the actor keeps
            // each key it read, so asking again reads no Keychain. Changed now, as it travels to the
            // person's other devices, where the last change wins.
            let changed = Date()
            for (record, opened) in kept {
                try record.reseal(opened.replacingTriggers(with: triggers), modified: changed, with: key(of: record))
            }
            try save()
        } catch {
            // A record already sealed again would otherwise go out with the next save.
            modelContext.rollback()
            throw error
        }
    }
}

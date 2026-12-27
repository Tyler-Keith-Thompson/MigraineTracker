import EnvelopeEncryption
import Foundation
import os
import SwiftData

// An actor because a ModelContext isn't Sendable and must be used from one place at a time: its
// own serial executor runs the context, so entries from any caller are sealed, written and read in
// turn, off the main actor. A Mutex would block a caller's thread for every SQLite round trip, which
// only pays if the hops ever cost more than the disk does.
// ModelActor by hand rather than @ModelActor, whose generated initializer takes the container
// alone, leaving no way to hand the actor its data key.
/// The store's one model context, which every read and write goes through, sealing each entry
/// with the store's data key and opening each with the key it names.
actor MigraineLogModelActor: ModelActor {
    private static let logger = Logger(subsystem: "MigraineLog", category: "MigraineLogModelActor")

    nonisolated let modelExecutor: any ModelExecutor
    nonisolated let modelContainer: ModelContainer
    /// The key every new entry is sealed under.
    let dataKey: DataKey
    /// Where a key other than ``dataKey`` comes from, for an entry sealed under one.
    private let dataKeys: any MigraineLogDataKeySource
    // Kept once read, as each read of the Keychain unwraps every key held.
    /// The keys other than ``dataKey`` read so far, by identifier.
    private var otherKeys: [Data: DataKey] = [:]

    /// The model actor over `modelContainer`, sealing entries under `dataKey` and opening those
    /// sealed under another key with the one `dataKeys` gives.
    init(modelContainer: ModelContainer, dataKey: DataKey, dataKeys: any MigraineLogDataKeySource) {
        modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
        self.modelContainer = modelContainer
        self.dataKey = dataKey
        self.dataKeys = dataKeys
    }

    /// The key `record` names: ``dataKey``, or another held one.
    ///
    /// - Throws: What ``MigraineLogDataKeySource/dataKey(identifiedBy:)`` throws for one other than
    ///   ``dataKey``: ``MigraineLogError/wrongDataKey`` when it isn't held.
    func key(of record: SealedMigraineEntry) throws(MigraineLogError) -> DataKey {
        let identifier = record.keyIdentifier
        if identifier == dataKey.identifier { return dataKey }
        if let key = otherKeys[identifier] { return key }
        let key = try dataKeys.dataKey(identifiedBy: identifier)
        otherKeys[identifier] = key
        return key
    }

    // The time a change is made is read here, where it is sealed, rather than from a clock a test
    // swaps. It is the version the person's devices keep the last of (LastWriterWins.swift), and, as
    // the entry's changedAt, the time the risk's models count the entry from, so it must be the time
    // of the change itself: the device's own clock, whatever the caller dated the entry by. No screen
    // shows it, and a test that needs an entry changed at a given time makes one with a changedAt.
    // The look and the insertion are one synchronous call, so of two appends of one entry at once the
    // second finds the first's record. Rejected: a unique identifier in the model, which would keep it
    // in the clear.
    /// Saves `entry`, changed now, or does nothing when ``holds(_:)`` finds it.
    ///
    /// - Throws: ``MigraineLogError/cannotSave`` when it can't be sealed or the store can't be
    ///   written; the entry is then dropped.
    func append(_ entry: MigraineEntry) throws(MigraineLogError) {
        guard !holds(entry) else { return }
        modelContext.insert(try SealedMigraineEntry(entry, modified: Date(), sealedWith: dataKey))
        try save()
    }

    // Found by opening the records filed in the hour the entry started in, since the identifier is
    // sealed: one indexed fetch and a few decrypts, where a scan would open the whole log. Every
    // record with the identifier goes, as a log can hold one entry in more than one record.
    // A record in that hour that won't open throws, as a read of the hour would, rather than be
    // passed over: it may be the very entry asked for, and nothing is removed while that's unknown.
    // Each is sealed again as a tombstone rather than deleted, so the removal reaches the person's
    // other devices and the entry can't come back from one of them.
    /// Removes every kept entry with the identifier of `entry`, looking among those filed in the hour
    /// `entry` started in, leaving its tombstone.
    ///
    /// - Parameter entry: The entry to remove, with the start it was kept with.
    /// - Throws: ``MigraineLogError/entryNotFound`` when no entry filed in that hour has its
    ///   identifier, ``MigraineLogError/cannotFetch`` when the store can't be read,
    ///   ``MigraineLogError/wrongDataKey`` or ``MigraineLogError/damagedEntry`` when an entry in that
    ///   hour won't open, or ``MigraineLogError/cannotSave`` when the store can't be written; nothing
    ///   is removed then.
    func remove(_ entry: MigraineEntry) throws(MigraineLogError) {
        let hour = SealedMigraineEntry.hour(of: entry.start)
        // Every record is opened before any is deleted, so one that won't open leaves no deletion
        // pending for the next save to write.
        var matching: [(record: SealedMigraineEntry, entry: MigraineEntry)] = []
        for record in try records(filedFrom: hour, through: hour) {
            if let opened = try record.entry(openedWith: key(of: record)), opened.id == entry.id {
                matching.append((record, opened))
            }
        }
        guard !matching.isEmpty else { throw .entryNotFound }
        let removed = Date()
        do {
            for (record, opened) in matching {
                try record.resealAsDeleted(opened, modified: removed, with: key(of: record))
            }
            try save()
        } catch {
            // A record already sealed again would otherwise go out with the next save.
            modelContext.rollback()
            throw error
        }
    }

    /// The kept entries that started within `interval`, its start and end included, earliest
    /// first.
    ///
    /// - Parameter interval: The span of time to read.
    /// - Returns: The entries, in order of their start.
    /// - Throws: ``MigraineLogError/cannotFetch`` when the store can't be read,
    ///   ``MigraineLogError/wrongDataKey`` when an entry in it was sealed under another key, or
    ///   ``MigraineLogError/damagedEntry`` when one was changed after it was sealed.
    func entries(in interval: DateInterval) throws(MigraineLogError) -> [MigraineEntry] {
        let start = interval.start
        let end = interval.end
        let records = try records(
            filedFrom: SealedMigraineEntry.hour(of: start),
            through: SealedMigraineEntry.hour(of: end)
        )
        // The hours at the range's ends hold entries outside it too, so each is checked against
        // the exact start it opens with. Tombstones hold no entry.
        var entries: [MigraineEntry] = []
        for record in records {
            if let entry = try record.entry(openedWith: key(of: record)) {
                entries.append(entry)
            }
        }
        return entries
            .filter { $0.start >= start && $0.start <= end }
            .sorted { $0.start < $1.start }
    }

    /// The records filed in the hours from `firstHour` through `lastHour`, in no set order.
    ///
    /// - Throws: ``MigraineLogError/cannotFetch`` when the store can't be read.
    func records(filedFrom firstHour: Int, through lastHour: Int) throws(MigraineLogError) -> [SealedMigraineEntry] {
        let descriptor = FetchDescriptor<SealedMigraineEntry>(
            predicate: #Predicate { $0.hour >= firstHour && $0.hour <= lastHour }
        )
        do {
            return try modelContext.fetch(descriptor)
        } catch {
            let error = error as NSError
            Self.logger.error("Fetching entries failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotFetch
        }
    }

    /// Writes what was inserted and deleted since the last save.
    ///
    /// - Throws: ``MigraineLogError/cannotSave`` when the store can't be written; the changes are
    ///   then rolled back.
    func save() throws(MigraineLogError) {
        do {
            try modelContext.save()
        } catch {
            // Unsaved changes would otherwise show up in later fetches and go out with the next save,
            // so a failed append would keep its entry after all, and a failed removal lose its own.
            modelContext.rollback()
            let error = error as NSError
            Self.logger.error("Saving failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
    }
}

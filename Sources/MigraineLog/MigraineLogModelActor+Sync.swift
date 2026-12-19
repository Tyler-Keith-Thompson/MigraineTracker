import Foundation
import os
import SwiftData

// What the person's other devices need from the log, and what they send back: records as they are
// kept, sealed, never opened on the way out. A record is marked synced only while it holds the
// version that was sent, so a change made while a send was under way goes out on the next one.
// What arrives is merged by name: a record this device doesn't hold is kept as it came, and one it
// holds keeps whichever version the last writer wins by (LastWriterWins.swift), the local one then
// marked to go out again when it wins, so the other devices take it too.
extension MigraineLogModelActor {
    private static let syncLogger = Logger(subsystem: "MigraineLog", category: "MigraineLogSync")

    /// Up to `limit` records the person's other devices don't hold in this version, each named
    /// first when it has no name yet.
    ///
    /// - Throws: ``MigraineLogError/cannotFetch`` when the store can't be read, or
    ///   ``MigraineLogError/cannotSave`` when a name can't be written.
    func unsyncedRecords(limit: Int) throws(MigraineLogError) -> [MigraineLogRecord] {
        // A fetch limit of 0 is none at all to SwiftData.
        guard limit > 0 else { return [] }
        var descriptor = FetchDescriptor<SealedMigraineEntry>(predicate: #Predicate { !$0.synced })
        descriptor.fetchLimit = limit
        let records = try fetch(descriptor)
        let unnamed = records.filter(\.syncName.isEmpty)
        if !unnamed.isEmpty {
            for record in unnamed {
                record.syncName = UUID().uuidString
            }
            try save()
        }
        return records.map(\.record)
    }

    /// Marks each kept record with the name and sealed bytes of one of `records` as held by the
    /// person's other devices; a record changed since is left to go out again.
    ///
    /// - Throws: ``MigraineLogError/cannotFetch`` when the store can't be read, or
    ///   ``MigraineLogError/cannotSave`` when it can't be written.
    func markSynced(_ records: [MigraineLogRecord]) throws(MigraineLogError) {
        let sent = Dictionary(records.map { ($0.name, $0.sealed) }) { _, last in last }
        let names = Array(sent.keys)
        let kept = try fetch(FetchDescriptor<SealedMigraineEntry>(predicate: #Predicate { names.contains($0.syncName) }))
        let marked = kept.filter { !$0.synced && sent[$0.syncName] == $0.sealed }
        guard !marked.isEmpty else { return }
        for record in marked {
            record.synced = true
        }
        try save()
    }

    // Opened before anything changes, so a record that won't open is passed over whole rather than
    // half merged. A record sealed under a key this device doesn't hold throws, as the sync hands the
    // store only records whose key it holds.
    /// Keeps each of `records`, sent by another of the person's devices, merged by name with those
    /// kept: a new one as it came, and of two versions of one the one the last writer wins by.
    ///
    /// A record that is damaged, or holds a layout this version doesn't read, is passed over and
    /// logged.
    ///
    /// - Throws: ``MigraineLogError/cannotFetch`` when the store can't be read,
    ///   ``MigraineLogError/wrongDataKey`` when a record is sealed under a key this device doesn't
    ///   hold, or what reading that key throws, or ``MigraineLogError/cannotSave`` when the store
    ///   can't be written; nothing changes then.
    func receive(_ records: [MigraineLogRecord]) throws(MigraineLogError) {
        var arrived: [String: (record: MigraineLogRecord, version: EntryVersion)] = [:]
        for record in records {
            let received = SealedMigraineEntry(record)
            let version: EntryVersion
            do throws(MigraineLogError) {
                version = try received.opened(with: key(of: received)).version
            } catch .damagedEntry {
                Self.syncLogger.notice("A record that didn't open was passed over")
                continue
            }
            if let earlier = arrived[record.name], !LastWriterWins.prefers(version, over: earlier.version) { continue }
            arrived[record.name] = (record, version)
        }
        let names = Array(arrived.keys)
        let kept = try fetch(FetchDescriptor<SealedMigraineEntry>(predicate: #Predicate { names.contains($0.syncName) }))
        var merges: [Merge] = []
        for record in kept {
            guard let remote = arrived[record.syncName] else { continue }
            let local = try record.opened(with: key(of: record)).version
            merges.append(Merge(record: record, remoteWins: LastWriterWins.prefers(remote.version, over: local), same: local == remote.version))
        }
        let held = Set(kept.map(\.syncName))
        for (name, remote) in arrived.sorted(by: { $0.key < $1.key }) where !held.contains(name) {
            modelContext.insert(SealedMigraineEntry(remote.record))
        }
        for merge in merges {
            let record = merge.record
            guard let remote = arrived[record.syncName]?.record else { continue }
            if merge.remoteWins {
                record.hour = remote.hour
                record.keyIdentifier = remote.keyIdentifier
                record.sealed = remote.sealed
                record.synced = true
            } else if merge.same {
                record.synced = true
            } else {
                // This device's version wins: it goes out again, in place of the one the others hold.
                record.synced = false
            }
        }
        try save()
    }

    /// Marks every record as one the person's other devices don't hold, so each goes out again, as
    /// to an iCloud account that never held them.
    ///
    /// - Throws: ``MigraineLogError/cannotFetch`` when the store can't be read, or
    ///   ``MigraineLogError/cannotSave`` when it can't be written.
    func markAllUnsynced() throws(MigraineLogError) {
        let synced = try fetch(FetchDescriptor<SealedMigraineEntry>(predicate: #Predicate { $0.synced }))
        guard !synced.isEmpty else { return }
        for record in synced {
            record.synced = false
        }
        try save()
    }

    /// The records `descriptor` finds.
    ///
    /// - Throws: ``MigraineLogError/cannotFetch`` when the store can't be read.
    private func fetch(_ descriptor: FetchDescriptor<SealedMigraineEntry>) throws(MigraineLogError) -> [SealedMigraineEntry] {
        do {
            return try modelContext.fetch(descriptor)
        } catch {
            let error = error as NSError
            Self.syncLogger.error("Fetching records failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotFetch
        }
    }
}

/// A record held here and what arrived of the same name: which version stays.
private struct Merge {
    /// The record held here.
    let record: SealedMigraineEntry
    /// Whether the version that arrived wins.
    let remoteWins: Bool
    /// Whether both are the same version.
    let same: Bool
}

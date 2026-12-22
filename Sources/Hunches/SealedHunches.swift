import EnvelopeEncryption
import Foundation
import MigraineLog
import os

// An actor, as the migraine log's model actor is: every call reads and writes the one list of
// records and the one file in turn, off the main thread, and the hops cost nothing beside a
// Keychain read or a write. The records are read from the file once and kept, so each call after
// the first reads no file.
// As the migraine log's handle does, a failure no later call can change (no key kept for sealed
// hunches, a hunch under a key this device doesn't hold, a key that doesn't unwrap) is remembered
// for the life of the process, so each call doesn't read the Keychain only to fail the same way;
// one that can pass (the file unreadable before the first unlock, a locked Keychain) is tried again.
/// The store's records, read on first use, opened with the keys they name, and written back whole
/// after each change.
actor SealedHunches {
    private static let logger = Logger(subsystem: "Hunches", category: "SealedHunches")

    private let storage: HunchStorage
    private let dataKeys: any HunchDataKeySource
    /// The records kept, in the order they were first kept here, or nil until read.
    private var records: [SealedHunch]?
    /// Where opening the store under its key stands.
    private var state = State.unopened
    // Kept once read, as each read of the Keychain unwraps every key held.
    /// The keys other than the current one read so far, by identifier.
    private var otherKeys: [Data: DataKey] = [:]

    /// The records kept in `storage`, sealed under the key `dataKeys` gives; nothing is read until
    /// the first call.
    init(_ storage: HunchStorage, dataKeys: any HunchDataKeySource) {
        self.storage = storage
        self.dataKeys = dataKeys
    }

    // MARK: The person's calls

    /// Every hunch kept, in the order first kept.
    func hunches() throws(HunchStoreError) -> [Hunch] {
        guard try heldKey() != nil else { return [] }
        var hunches: [Hunch] = []
        for record in try loaded() {
            if let hunch = try record.opened(with: key(of: record)).hunch {
                hunches.append(hunch)
            }
        }
        return hunches
    }

    // The time a change is made is read here, where it is sealed, as the migraine log reads it: it
    // is the version the person's devices keep the last of (LastWriterWins), a value rather than a
    // dependency to swap, and no screen shows it.
    /// Keeps `hunch` in place of the one kept with its identifier, or as a new one.
    func keep(_ hunch: Hunch) throws(HunchStoreError) {
        let current = try key(for: .personLogged)
        var updated = try loaded()
        let changed = Date()
        var found = false
        for index in updated.indices {
            let key = try key(of: updated[index])
            let opened = try updated[index].opened(with: key)
            if opened.hunch != nil, opened.id == hunch.id {
                try updated[index].reseal(hunch, modified: changed, with: key)
                found = true
            }
        }
        if !found {
            updated.append(try SealedHunch(hunch, modified: changed, sealedWith: current))
        }
        try write(updated)
    }

    // Sealed again as a tombstone rather than deleted, so the removal reaches the person's other
    // devices and the hunch can't come back from one of them.
    /// Removes the hunch kept with the identifier `id`, leaving its tombstone.
    func remove(_ id: UUID) throws(HunchStoreError) {
        guard try heldKey() != nil else { throw .hunchNotFound }
        var updated = try loaded()
        let removed = Date()
        var found = false
        for index in updated.indices {
            let key = try key(of: updated[index])
            let opened = try updated[index].opened(with: key)
            if opened.hunch != nil, opened.id == id {
                try updated[index].resealAsDeleted(id, modified: removed, with: key)
                found = true
            }
        }
        guard found else { throw .hunchNotFound }
        try write(updated)
    }

    // MARK: The sync's calls

    /// Up to `limit` records the person's other devices don't hold in this version.
    func unsyncedRecords(limit: Int) throws(HunchStoreError) -> [HunchRecord] {
        guard limit > 0, try heldKey() != nil else { return [] }
        return try loaded().filter { !$0.synced }.prefix(limit).map(\.record)
    }

    /// Marks each kept record with the name and sealed bytes of one of `records` as held by the
    /// person's other devices; a record changed since is left to go out again.
    func markSynced(_ records: [HunchRecord]) throws(HunchStoreError) {
        guard try heldKey() != nil else { return }
        let sent = Dictionary(records.map { ($0.name, $0.sealed) }) { _, last in last }
        var updated = try loaded()
        var changed = false
        for index in updated.indices where !updated[index].synced && sent[updated[index].name] == updated[index].sealed {
            updated[index].synced = true
            changed = true
        }
        guard changed else { return }
        try write(updated)
    }

    // Opened before anything changes, so a record that won't open is passed over whole rather than
    // half merged; one under a key this device doesn't hold throws, as the sync hands the store only
    // records whose key it holds. Merged by name as the migraine log merges its entries: a record
    // not held is kept as it came, and of two versions of one the one the last writer wins by stays,
    // the local one marked to go out again when it wins.
    /// Keeps each of `records`, sent by another of the person's devices, merged by name with those
    /// kept.
    func receive(_ records: [HunchRecord]) throws(HunchStoreError) {
        guard !records.isEmpty else { return }
        _ = try key(for: .background)
        var arrived: [String: (record: HunchRecord, version: EntryVersion)] = [:]
        for record in records {
            let received = SealedHunch(record)
            let version: EntryVersion
            do throws(HunchStoreError) {
                version = try received.opened(with: key(of: received)).version
            } catch .damagedHunch {
                Self.logger.notice("A record that didn't open was passed over")
                continue
            }
            if let earlier = arrived[record.name], !LastWriterWins.prefers(version, over: earlier.version) { continue }
            arrived[record.name] = (record, version)
        }
        var updated = try loaded()
        var held = Set<String>()
        for index in updated.indices {
            guard let remote = arrived[updated[index].name] else { continue }
            held.insert(updated[index].name)
            let local = try updated[index].opened(with: key(of: updated[index])).version
            if LastWriterWins.prefers(remote.version, over: local) {
                updated[index].keyIdentifier = remote.record.keyIdentifier
                updated[index].sealed = remote.record.sealed
                updated[index].synced = true
            } else {
                // The same version is held by the others; this device's own, when it wins, goes out
                // again in place of theirs.
                updated[index].synced = local == remote.version
            }
        }
        for (name, remote) in arrived.sorted(by: { $0.key < $1.key }) where !held.contains(name) {
            updated.append(SealedHunch(remote.record))
        }
        try write(updated)
    }

    /// Marks every record as one the person's other devices don't hold, so each goes out again.
    func markAllUnsynced() throws(HunchStoreError) {
        guard try heldKey() != nil else { return }
        var updated = try loaded()
        guard updated.contains(where: \.synced) else { return }
        for index in updated.indices {
            updated[index].synced = false
        }
        try write(updated)
    }

    // MARK: Records under missing keys

    // Read afresh each time, never from a failure remembered: a key another device shared since may
    // open what an earlier call couldn't. A failure remembered then no longer holds, so it is
    // forgotten and the next call opens the store under the keys held now.
    /// Whether the store holds a record sealed under a key this device doesn't hold.
    func holdsRecordsUnderMissingKeys() throws(HunchStoreError) -> Bool {
        let missing = try missingKeys(in: loaded())
        if missing.isEmpty, case .failed(let error) = state, error == .missingDataKey || error == .wrongDataKey {
            state = .unopened
        }
        return !missing.isEmpty
    }

    // The person asked for it, so the key is made as for a hunch they write: at once, even while key
    // sharing holds the creation gate. No tombstone is left, so nothing goes to the person's other
    // devices or iCloud.
    /// Removes every record sealed under a key this device doesn't hold, then opens the store under
    /// the key it holds, making one when it holds none.
    func removeRecordsUnderMissingKeys() throws(HunchStoreError) {
        let kept = try loaded()
        let missing = try missingKeys(in: kept)
        if !missing.isEmpty {
            try write(kept.filter { !missing.contains($0.keyIdentifier) })
        }
        state = .unopened
        _ = try key(for: .personLogged)
    }

    // MARK: Reading, writing and keys

    /// The records kept, read from the storage the first time.
    ///
    /// - Throws: ``HunchStoreError/cannotOpenStore`` when the file can't be read.
    private func loaded() throws(HunchStoreError) -> [SealedHunch] {
        if let records {
            return records
        }
        let read = try storage.read()
        records = read
        return read
    }

    /// Writes `updated` in place of the records kept, which they then are.
    ///
    /// - Throws: ``HunchStoreError/cannotSave`` when the storage can't be written; the records kept
    ///   stay as they were.
    private func write(_ updated: [SealedHunch]) throws(HunchStoreError) {
        try storage.write(updated)
        records = updated
    }

    /// The identifiers of the keys `records` are sealed under that this device doesn't hold.
    private func missingKeys(in records: [SealedHunch]) throws(HunchStoreError) -> Set<Data> {
        var missing = Set<Data>()
        for identifier in Set(records.map(\.keyIdentifier)) {
            do throws(HunchStoreError) {
                _ = try dataKeys.dataKey(identifiedBy: identifier)
            } catch .wrongDataKey {
                missing.insert(identifier)
            }
        }
        return missing
    }

    // Nothing is kept when there is nothing to open: the store isn't opened for later calls, so the
    // first call after a key exists (a hunch the person writes, a key another device shares) opens
    // it under that key.
    /// The key new hunches are sealed under, never making one: nil when the store holds no record
    /// and the device holds no key.
    private func heldKey() throws(HunchStoreError) -> DataKey? {
        if let opened = try opened() {
            return opened
        }
        let records = try loaded()
        return try remembering { () throws(HunchStoreError) -> DataKey? in
            let held: DataKey? = if records.isEmpty {
                try dataKeys.heldDataKey()
            } else {
                try dataKeys.dataKey(sealedHunchesExist: true, for: .background)
            }
            guard let key = held else { return nil }
            return try open(records, under: key)
        }
    }

    /// The key new hunches are sealed under, made when the device holds none and the store holds no
    /// record.
    ///
    /// - Parameter purpose: What the call is for, which decides whether a key may be made while the
    ///   ``/EnvelopeEncryption/DataKeyCreationGate`` is held.
    private func key(for purpose: DataKeyCreationGate.Purpose) throws(HunchStoreError) -> DataKey {
        if let opened = try opened() {
            return opened
        }
        let records = try loaded()
        return try remembering { () throws(HunchStoreError) -> DataKey in
            try open(records, under: dataKeys.dataKey(sealedHunchesExist: !records.isEmpty, for: purpose))
        }
    }

    // Every record's key checked, not one: a store holds a handful, and one sealed under a key this
    // device doesn't hold would otherwise fail only the calls that reach it.
    /// Opens the store under `key`, once every one of `records` names a key this device holds.
    private func open(_ records: [SealedHunch], under key: DataKey) throws(HunchStoreError) -> DataKey {
        for identifier in Set(records.map(\.keyIdentifier)) where identifier != key.identifier {
            otherKeys[identifier] = try dataKeys.dataKey(identifiedBy: identifier)
        }
        state = .opened(key)
        return key
    }

    /// The key `record` names: the current one, or another held one.
    ///
    /// - Throws: ``HunchStoreError/wrongDataKey`` when it isn't held.
    private func key(of record: SealedHunch) throws(HunchStoreError) -> DataKey {
        if case .opened(let current) = state, record.keyIdentifier == current.identifier {
            return current
        }
        if let key = otherKeys[record.keyIdentifier] {
            return key
        }
        let key = try dataKeys.dataKey(identifiedBy: record.keyIdentifier)
        otherKeys[record.keyIdentifier] = key
        return key
    }

    /// The key the store was opened under, nil while it isn't.
    ///
    /// - Throws: The failure remembered for the life of the process, once one was.
    private func opened() throws(HunchStoreError) -> DataKey? {
        switch state {
        case .unopened: nil
        case .opened(let key): key
        case .failed(let error): throw error
        }
    }

    /// What `open` gives, remembering the failure it throws when no later call can change it.
    private func remembering<Opened>(_ open: () throws(HunchStoreError) -> Opened) throws(HunchStoreError) -> Opened {
        do {
            return try open()
        } catch {
            if error.lastsForTheProcess {
                state = .failed(error)
            }
            throw error
        }
    }
}

extension SealedHunches {
    /// Where opening the store stands.
    private enum State {
        /// Not opened yet, or last tried and failed in a way a later call may not.
        case unopened
        /// Opened under the key new hunches are sealed under.
        case opened(DataKey)
        /// Failed in a way no later call in this process can change.
        case failed(HunchStoreError)
    }
}

extension HunchStoreError {
    /// Whether the failure stays the same however often the store is opened again in this process.
    fileprivate var lastsForTheProcess: Bool {
        switch self {
        case .missingDataKey, .wrongDataKey, .cannotUnwrapDataKey: true
        case .cannotOpenStore, .cannotSave, .dataKeyUnavailable, .damagedHunch, .hunchNotFound: false
        }
    }
}

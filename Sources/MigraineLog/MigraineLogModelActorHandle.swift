import EnvelopeEncryption
import Foundation
import os
import SwiftData

// As PressureHistory's handle does, and for the same reasons (repeated rather than shared;
// MigraineLogDataKeySource.swift says why): the store is opened, and its model actor made, inside
// this actor's isolation, so the Keychain read and every save and fetch run off the main thread,
// where the screen that resolves the store would otherwise put its ModelContext. It is made once and
// shared by every call, so reads and writes go through one context in turn, which a failed save's
// rollback relies on.
// A store that couldn't be opened for a reason that can pass (before the first unlock after a
// restart, say) is tried again on the next call. A failure no later call can change (no key kept for
// sealed entries, entries under another key, a key that doesn't unwrap) is remembered for the life
// of the process instead, so each call doesn't read the Keychain and the store again only to fail
// the same way.
/// Opens the store and makes its one model actor on first use, off the main thread.
actor MigraineLogModelActorHandle {
    private static let logger = Logger(subsystem: "MigraineLog", category: "MigraineLogModelActorHandle")

    private let storage: MigraineLogStorage
    private let dataKeys: any MigraineLogDataKeySource
    private var state = State.unopened

    /// A handle over the store kept in `storage`, sealed under the key `dataKeys` gives, which opens
    /// nothing until a model actor is asked for.
    init(_ storage: MigraineLogStorage, dataKeys: any MigraineLogDataKeySource) {
        self.storage = storage
        self.dataKeys = dataKeys
    }

    /// The store's model actor, made on the first call that opens the store and returned by every
    /// later one.
    ///
    /// - Parameter purpose: What the call is for, which decides whether opening the store may make
    ///   the data key while the ``/EnvelopeEncryption/DataKeyCreationGate`` is held.
    /// - Throws: ``MigraineLogError/cannotOpenStore`` when the store can't be opened,
    ///   ``MigraineLogError/missingDataKey``, ``MigraineLogError/wrongDataKey``,
    ///   ``MigraineLogError/cannotUnwrapDataKey`` or ``MigraineLogError/dataKeyUnavailable`` when
    ///   its data key can't be had. The first three, once thrown, are thrown by every later call
    ///   without trying again.
    func modelActor(for purpose: DataKeyCreationGate.Purpose) throws(MigraineLogError) -> MigraineLogModelActor {
        if let modelActor = try opened() {
            return modelActor
        }
        let modelActor = try remembering { () throws(MigraineLogError) in
            let store = try openStore()
            return try store.modelActor(
                sealedUnder: dataKeys.dataKey(sealedEntriesExist: store.holdsEntries, for: purpose),
                dataKeys: dataKeys
            )
        }
        state = .opened(modelActor)
        return modelActor
    }

    // Nothing is kept when there is nothing to open: the store isn't opened for later calls, so the
    // first call after a key exists (a migraine the person logs, a key another device shares) opens
    // it under that key.
    /// The store's model actor as ``modelActor(for:)`` gives it, but never making the data key: nil
    /// when the store holds no sealed entry and the device holds no key, so a call that only reads,
    /// or changes what is there, has nothing to act on.
    ///
    /// - Throws: What ``modelActor(for:)`` throws.
    func modelActorWithoutMakingAKey() throws(MigraineLogError) -> MigraineLogModelActor? {
        if let modelActor = try opened() {
            return modelActor
        }
        let modelActor = try remembering { () throws(MigraineLogError) -> MigraineLogModelActor? in
            let store = try openStore()
            let dataKey = try store.holdsEntries ? dataKeys.dataKey(sealedEntriesExist: true, for: .background) : dataKeys.heldDataKey()
            guard let dataKey else { return nil }
            return try store.modelActor(sealedUnder: dataKey, dataKeys: dataKeys)
        }
        guard let modelActor else { return nil }
        state = .opened(modelActor)
        return modelActor
    }

    /// The model actor made already, nil while the store isn't opened.
    ///
    /// - Throws: The failure remembered for the life of the process, once one was.
    private func opened() throws(MigraineLogError) -> MigraineLogModelActor? {
        switch state {
        case .unopened:
            return nil
        case .opened(let modelActor):
            return modelActor
        case .failed(let error):
            throw error
        }
    }

    /// What `open` gives, remembering the failure it throws when no later call can change it.
    private func remembering<Opened>(_ open: () throws(MigraineLogError) -> Opened) throws(MigraineLogError) -> Opened {
        do {
            return try open()
        } catch {
            if error.lastsForTheProcess {
                state = .failed(error)
            }
            throw error
        }
    }

    private func openStore() throws(MigraineLogError) -> OpenedStore {
        if case .file(let url) = storage {
            url.protectDirectory()
        }
        let container: ModelContainer
        do {
            container = try ModelContainer.opened(for: SealedMigraineEntry.self, configuration: storage.configuration)
        } catch {
            let error = error as NSError
            Self.logger.error("Opening the store failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
        if case .file(let url) = storage {
            url.protectStoreFiles()
            url.excludeStoreFilesFromBackup()
        }
        return try Self.read(container)
    }

    /// `container`'s store, with its earliest entry.
    ///
    /// - Throws: ``MigraineLogError/cannotOpenStore`` when the store can't be read.
    private static func read(_ container: ModelContainer) throws(MigraineLogError) -> OpenedStore {
        let context = ModelContext(container)
        // The earliest hour, so the record this check reads is the same every time the store
        // opens: with no sort, SQLite may return any row, and a check that reads a different
        // record from one open to the next can't be tested (MT-42).
        var descriptor = FetchDescriptor<SealedMigraineEntry>(sortBy: [SortDescriptor(\.hour)])
        descriptor.fetchLimit = 1
        do {
            return OpenedStore(container: container, first: try context.fetch(descriptor).first)
        } catch {
            let error = error as NSError
            logger.error("Reading the store failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
    }
}

extension MigraineLogModelActorHandle {
    // Read afresh each time, never from a failure remembered: a key another device shared since may
    // open what an earlier call couldn't. A failure remembered then no longer holds, so it is
    // forgotten and the next call opens the store under the keys held now.
    /// Whether the store holds a record sealed under a key this device doesn't hold, which no call
    /// opens until another device shares that key.
    ///
    /// - Throws: ``MigraineLogError/cannotOpenStore`` when the store can't be opened or read,
    ///   ``MigraineLogError/cannotFetch`` when its records' keys can't be read, or
    ///   ``MigraineLogError/cannotUnwrapDataKey`` or ``MigraineLogError/dataKeyUnavailable`` when the
    ///   keys held can't be.
    func holdsRecordsUnderMissingKeys() async throws(MigraineLogError) -> Bool {
        if case .opened(let modelActor) = state {
            return try await modelActor.holdsRecordsUnderMissingKeys(dataKeys: dataKeys)
        }
        // No model actor yet, so a context of its own, which nothing else holds.
        let missing = try RecordsUnderMissingKeys(in: ModelContext(openStore().container), dataKeys: dataKeys)
        if !missing.exist, case .failed(let error) = state, error.isAboutAMissingKey {
            state = .unopened
        }
        return missing.exist
    }

    // The person asked for it, so the key is made as for an entry they log: at once, even while key
    // sharing holds the creation gate. A key another device shares later joins it. Records under the
    // missing key still in the sync's inbox open then; the ones removed here come back only when the
    // sync fetches the zone again from the start.
    // An opened store is the end of opening, so the hop to its model actor, which lets other calls on
    // this actor run meanwhile, finds nothing changed after it. A store not opened yet is cleared
    // through a context of its own before the model actor exists, so no context holds what it removed.
    /// Removes every record sealed under a key this device doesn't hold, then opens the store under
    /// the key it holds, making one when it holds none.
    ///
    /// Records under a key held stay. Nothing is removed from iCloud or the sync's inbox.
    ///
    /// - Throws: What ``holdsRecordsUnderMissingKeys()`` throws, ``MigraineLogError/cannotSave`` when
    ///   the store can't be written, or what making the key throws.
    func removeRecordsUnderMissingKeys() async throws(MigraineLogError) {
        if case .opened(let modelActor) = state {
            try await modelActor.removeRecordsUnderMissingKeys(dataKeys: dataKeys)
            return
        }
        let container = try openStore().container
        let context = ModelContext(container)
        try RecordsUnderMissingKeys(in: context, dataKeys: dataKeys).remove(from: context)
        let store = try Self.read(container)
        let dataKey = try dataKeys.dataKey(sealedEntriesExist: store.holdsEntries, for: .personLogged)
        state = .opened(try store.modelActor(sealedUnder: dataKey, dataKeys: dataKeys))
    }
}

extension MigraineLogModelActorHandle {
    /// The store opened, before its data key is known.
    private struct OpenedStore {
        let container: ModelContainer
        /// The entry of the earliest hour, nil when the store holds none.
        let first: SealedMigraineEntry?

        /// Whether the store holds a sealed entry, which a new key couldn't open.
        var holdsEntries: Bool { first != nil }

        /// The model actor over the store, its new entries sealed under `dataKey`.
        ///
        /// - Throws: What ``MigraineLogDataKeySource/dataKey(identifiedBy:)`` throws when the
        ///   store's entries are sealed under a key other than `dataKey`.
        func modelActor(sealedUnder dataKey: DataKey, dataKeys: any MigraineLogDataKeySource) throws(MigraineLogError) -> MigraineLogModelActor {
            // One entry tells: the store seals every entry under a key it held when it opened, the
            // current one, or one another of the person's devices shared since. A key this device
            // doesn't hold at all means the store holds another key's log.
            if let first, first.keyIdentifier != dataKey.identifier {
                _ = try dataKeys.dataKey(identifiedBy: first.keyIdentifier)
            }
            return MigraineLogModelActor(modelContainer: container, dataKey: dataKey, dataKeys: dataKeys)
        }
    }
}

extension MigraineLogModelActorHandle {
    /// Where opening the store stands.
    private enum State {
        /// Not opened yet, or last tried and failed in a way a later call may not.
        case unopened
        /// Opened, with the model actor every call goes through.
        case opened(MigraineLogModelActor)
        /// Failed in a way no later call in this process can change.
        case failed(MigraineLogError)
    }
}

extension MigraineLogError {
    /// Whether the failure is that a record is sealed under a key this device doesn't hold.
    fileprivate var isAboutAMissingKey: Bool {
        self == .missingDataKey || self == .wrongDataKey
    }

    /// Whether the failure stays the same however often the store is opened again in this process.
    fileprivate var lastsForTheProcess: Bool {
        switch self {
        case .missingDataKey: true
        case .wrongDataKey: true
        case .cannotUnwrapDataKey: true
        case .cannotOpenStore, .cannotSave, .cannotFetch, .dataKeyUnavailable, .damagedEntry, .entryNotFound: false
        }
    }
}

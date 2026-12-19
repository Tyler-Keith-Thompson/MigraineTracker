import EnvelopeEncryption
import Foundation
import os
import SwiftData

// The store is opened, and its model actor made, here, inside this actor's isolation, and not where
// the store is made. The factory runs wherever the store is first resolved, which is the main
// thread for a view's @ConstructorInjected, and a ModelContext made on the main thread does its work
// on the main queue, so every save and fetch would hold up the UI; so would the Keychain read and a
// migration. A plain actor's methods never run on the main thread, so neither does the context made
// in one. It is made once and shared by every call, so reads and writes still go through one
// context in turn, which a failed save's rollback relies on.
// A store that couldn't be opened for a reason that can pass is tried again on the next call: the
// case that reaches it is a launch before the first unlock after a restart, while the Keychain and
// Application Support are still protected, and a call after the unlock then opens it. A failure no
// later call can change (no key kept for sealed readings, readings under another key, a key that
// doesn't unwrap) is remembered for the life of the process instead, so each call doesn't read the
// Keychain and the store again only to fail the same way.
// No test pins the thread: the context's queue can't be seen from outside without a hook added for
// tests, which AGENTS.md rules out, and timing the main thread wouldn't be deterministic.
/// Opens the store and makes its one model actor on first use, off the main thread.
actor PressureHistoryModelActorHandle {
    private static let logger = Logger(subsystem: "PressureHistory", category: "PressureHistoryModelActorHandle")

    private let storage: PressureHistoryStorage
    /// Where the store's data key comes from.
    let dataKeys: any PressureHistoryDataKeySource
    private var state = State.unopened

    /// A handle over the store kept in `storage`, sealed under the key `dataKeys` gives, which opens
    /// nothing until a model actor is asked for.
    init(_ storage: PressureHistoryStorage, dataKeys: any PressureHistoryDataKeySource) {
        self.storage = storage
        self.dataKeys = dataKeys
    }

    /// The store's model actor, made on the first call that opens the store and returned by every
    /// later one.
    ///
    /// - Throws: ``PressureHistoryError/cannotOpenStore`` when the store can't be opened,
    ///   ``PressureHistoryError/missingDataKey``, ``PressureHistoryError/wrongDataKey``,
    ///   ``PressureHistoryError/cannotUnwrapDataKey`` or
    ///   ``PressureHistoryError/dataKeyUnavailable`` when its data key can't be had, or what a
    ///   rewrite of a store written before sealing throws. The first three, once thrown, are
    ///   thrown by every later call without trying again.
    func modelActor() throws(PressureHistoryError) -> PressureHistoryModelActor {
        if let modelActor = try opened() {
            return modelActor
        }
        let modelActor = try remembering { () throws(PressureHistoryError) in
            let store = try openStore()
            return try store.modelActor(sealedUnder: dataKeys.dataKey(sealedReadingsExist: store.holdsRecords, for: .background), dataKeys: dataKeys)
        }
        state = .opened(modelActor)
        return modelActor
    }

    // Nothing is kept when there is nothing to open: the store isn't opened for later calls, so the
    // first call after a key exists (one another device shares, or one made once the creation gate
    // opens) opens it under that key.
    /// The store's model actor as ``modelActor()`` gives it, but never making the data key: nil when
    /// the store holds no sealed reading or summary and the device holds no key, so a call that only
    /// reads, or changes what is there, has nothing to act on.
    ///
    /// A store written before sealing is still rewritten sealed first, which makes the key it
    /// needs, as for ``modelActor()``.
    ///
    /// - Throws: What ``modelActor()`` throws.
    func modelActorWithoutMakingAKey() throws(PressureHistoryError) -> PressureHistoryModelActor? {
        if let modelActor = try opened() {
            return modelActor
        }
        let modelActor = try remembering { () throws(PressureHistoryError) -> PressureHistoryModelActor? in
            let store = try openStore()
            let dataKey = try store.holdsRecords ? dataKeys.dataKey(sealedReadingsExist: true, for: .background) : dataKeys.heldDataKey()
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
    private func opened() throws(PressureHistoryError) -> PressureHistoryModelActor? {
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
    private func remembering<Opened>(_ open: () throws(PressureHistoryError) -> Opened) throws(PressureHistoryError) -> Opened {
        do {
            return try open()
        } catch {
            if error.lastsForTheProcess {
                state = .failed(error)
            }
            throw error
        }
    }

    private func openStore() throws(PressureHistoryError) -> OpenedStore {
        if case .file(let url) = storage {
            url.protectDirectory()
            try sealPlaintextReadings(at: url)
        }
        let container: ModelContainer
        do {
            container = try ModelContainer.opened(for: PressureHistoryStorage.sealedModels, configuration: storage.configuration)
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

    /// `container`'s store, with the keys its earliest records are sealed under.
    ///
    /// - Throws: ``PressureHistoryError/cannotOpenStore`` when the store can't be read.
    private static func read(_ container: ModelContainer) throws(PressureHistoryError) -> OpenedStore {
        let context = ModelContext(container)
        // The earliest hour of each kind, so the records this check reads are the same every time
        // the store opens: with no sort, SQLite may return any row, and a check that reads a
        // different record from one open to the next can't be tested (MT-42). Both kinds, as a
        // history whose readings were all summed up holds summaries alone.
        var readings = FetchDescriptor<SealedPressureReading>(sortBy: [SortDescriptor(\.hour)])
        readings.fetchLimit = 1
        var summaries = FetchDescriptor<SealedHourlyPressure>(sortBy: [SortDescriptor(\.hour)])
        summaries.fetchLimit = 1
        do {
            return OpenedStore(
                container: container,
                keyIdentifiers: try context.fetch(readings).map(\.keyIdentifier) + context.fetch(summaries).map(\.keyIdentifier)
            )
        } catch {
            let error = error as NSError
            logger.error("Reading the store failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
    }
}

extension PressureHistoryModelActorHandle {
    // Read afresh each time, never from a failure remembered: a key another device shared since may
    // open what an earlier call couldn't. A failure remembered then no longer holds, so it is
    // forgotten and the next call opens the store under the keys held now.
    /// Whether the store holds a reading or summary sealed under a key this device doesn't hold,
    /// which no call opens until another device shares that key.
    ///
    /// - Throws: ``PressureHistoryError/cannotOpenStore`` when the store can't be opened or read,
    ///   ``PressureHistoryError/cannotFetch`` when its records' keys can't be read, or
    ///   ``PressureHistoryError/cannotUnwrapDataKey`` or ``PressureHistoryError/dataKeyUnavailable``
    ///   when the keys held can't be.
    func holdsRecordsUnderMissingKeys() async throws(PressureHistoryError) -> Bool {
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
    /// Removes every reading and summary sealed under a key this device doesn't hold, then opens the
    /// store under the key it holds, making one when it holds none.
    ///
    /// Records under a key held stay. Nothing is removed from iCloud or the sync's inbox.
    ///
    /// - Throws: What ``holdsRecordsUnderMissingKeys()`` throws, ``PressureHistoryError/cannotSave``
    ///   when the store can't be written, which keeps every record, or what making the key throws.
    func removeRecordsUnderMissingKeys() async throws(PressureHistoryError) {
        if case .opened(let modelActor) = state {
            try await modelActor.removeRecordsUnderMissingKeys(dataKeys: dataKeys)
            return
        }
        let container = try openStore().container
        let context = ModelContext(container)
        try RecordsUnderMissingKeys(in: context, dataKeys: dataKeys).remove(from: context)
        let store = try Self.read(container)
        let dataKey = try dataKeys.dataKey(sealedReadingsExist: store.holdsRecords, for: .personLogged)
        state = .opened(try store.modelActor(sealedUnder: dataKey, dataKeys: dataKeys))
    }
}

extension PressureHistoryModelActorHandle {
    /// The store opened, before its data key is known.
    private struct OpenedStore {
        let container: ModelContainer
        /// The keys the earliest reading and the earliest summary are sealed under, none for a
        /// kind the store holds none of.
        let keyIdentifiers: [Data]

        /// Whether the store holds a sealed reading or summary, which a new key couldn't open.
        var holdsRecords: Bool { !keyIdentifiers.isEmpty }

        /// The model actor over the store, its new records sealed under `dataKey`.
        ///
        /// - Throws: What ``PressureHistoryDataKeySource/dataKey(identifiedBy:)`` throws when one
        ///   of the store's records is sealed under a key other than `dataKey`.
        func modelActor(sealedUnder dataKey: DataKey, dataKeys: any PressureHistoryDataKeySource) throws(PressureHistoryError)
            -> PressureHistoryModelActor {
            // One record of each kind tells: the store seals every record under a key it held when
            // it opened, the current one, or one another of the person's devices shared since. A key
            // this device doesn't hold at all means the store holds another key's history (MT-36).
            for identifier in keyIdentifiers where identifier != dataKey.identifier {
                _ = try dataKeys.dataKey(identifiedBy: identifier)
            }
            return PressureHistoryModelActor(modelContainer: container, dataKey: dataKey, dataKeys: dataKeys)
        }
    }
}

extension PressureHistoryModelActorHandle {
    /// Where opening the store stands.
    private enum State {
        /// Not opened yet, or last tried and failed in a way a later call may not.
        case unopened
        /// Opened, with the model actor every call goes through.
        case opened(PressureHistoryModelActor)
        /// Failed in a way no later call in this process can change.
        case failed(PressureHistoryError)
    }
}

extension PressureHistoryError {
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
        // A forecast is refused before the store is opened, so opening never fails with it.
        case .cannotOpenStore, .cannotSave, .cannotFetch, .dataKeyUnavailable, .forecastNotKept: false
        }
    }
}

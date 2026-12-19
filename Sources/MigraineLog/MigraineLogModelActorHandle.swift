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
        switch state {
        case .opened(let modelActor):
            return modelActor
        case .failed(let error):
            throw error
        case .unopened:
            do {
                let modelActor = try open(for: purpose)
                state = .opened(modelActor)
                return modelActor
            } catch {
                if error.lastsForTheProcess {
                    state = .failed(error)
                }
                throw error
            }
        }
    }

    private func open(for purpose: DataKeyCreationGate.Purpose) throws(MigraineLogError) -> MigraineLogModelActor {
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
        let context = ModelContext(container)
        // The earliest hour, so the record this check reads is the same every time the store
        // opens: with no sort, SQLite may return any row, and a check that reads a different
        // record from one open to the next can't be tested (MT-42).
        var descriptor = FetchDescriptor<SealedMigraineEntry>(sortBy: [SortDescriptor(\.hour)])
        descriptor.fetchLimit = 1
        let first: SealedMigraineEntry?
        do {
            first = try context.fetch(descriptor).first
        } catch {
            let error = error as NSError
            Self.logger.error("Reading the store failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
        let dataKey = try dataKeys.dataKey(sealedEntriesExist: first != nil, for: purpose)
        // One entry tells: the store seals every entry under a key it held when it opened, the
        // current one, or one another of the person's devices shared since. A key this device
        // doesn't hold at all means the store holds another key's log.
        if let first, first.keyIdentifier != dataKey.identifier {
            _ = try dataKeys.dataKey(identifiedBy: first.keyIdentifier)
        }
        return MigraineLogModelActor(modelContainer: container, dataKey: dataKey, dataKeys: dataKeys)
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

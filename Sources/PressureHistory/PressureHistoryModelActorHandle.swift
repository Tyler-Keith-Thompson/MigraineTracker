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
        switch state {
        case .opened(let modelActor):
            return modelActor
        case .failed(let error):
            throw error
        case .unopened:
            do {
                let modelActor = try open()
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

    private func open() throws(PressureHistoryError) -> PressureHistoryModelActor {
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
        let context = ModelContext(container)
        // The earliest hour of each kind, so the records this check reads are the same every time
        // the store opens: with no sort, SQLite may return any row, and a check that reads a
        // different record from one open to the next can't be tested (MT-42). Both kinds, as a
        // history whose readings were all summed up holds summaries alone.
        var readings = FetchDescriptor<SealedPressureReading>(sortBy: [SortDescriptor(\.hour)])
        readings.fetchLimit = 1
        var summaries = FetchDescriptor<SealedHourlyPressure>(sortBy: [SortDescriptor(\.hour)])
        summaries.fetchLimit = 1
        let keyIdentifiers: [Data]
        do {
            keyIdentifiers = try context.fetch(readings).map(\.keyIdentifier) + context.fetch(summaries).map(\.keyIdentifier)
        } catch {
            let error = error as NSError
            Self.logger.error("Reading the store failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotOpenStore
        }
        let dataKey = try dataKeys.dataKey(sealedReadingsExist: !keyIdentifiers.isEmpty)
        // One record of each kind tells: the store seals every record under a key it held when it
        // opened, the current one, or one another of the person's devices shared since. A key this
        // device doesn't hold at all means the store holds another key's history (MT-36).
        for identifier in keyIdentifiers where identifier != dataKey.identifier {
            _ = try dataKeys.dataKey(identifiedBy: identifier)
        }
        return PressureHistoryModelActor(modelContainer: container, dataKey: dataKey, dataKeys: dataKeys)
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

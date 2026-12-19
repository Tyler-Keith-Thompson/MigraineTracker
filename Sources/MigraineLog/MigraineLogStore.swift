import Afluent
import DependencyInjection
import Foundation
import Mockable

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a MigraineLogError or, once cancelled, CancellationError.
/// Every migraine the person has logged, sealed and kept on the device, read back by time range,
/// with what came before it changed when the person says, and removed when it was logged by
/// mistake.
///
/// Each entry is sealed with AES-256-GCM under the data key before it reaches the store; only the
/// hour it started in is kept in the clear, for range queries.
@Mockable
public protocol MigraineLogStore: Sendable {
    /// Keeps `entry`, as work that runs when it is executed.
    ///
    /// Every entry is kept, one already kept included: the log holds it twice. The first entry
    /// makes the data key when the device holds none, even while the
    /// ``/EnvelopeEncryption/DataKeyCreationGate`` is held: the person's own log never waits for
    /// another of their devices.
    ///
    /// - Parameter entry: The migraine to keep.
    /// - Returns: Work that keeps the entry, and throws ``MigraineLogError/cannotOpenStore`` when
    ///   the store couldn't be opened, ``MigraineLogError/missingDataKey``,
    ///   ``MigraineLogError/wrongDataKey``, ``MigraineLogError/cannotUnwrapDataKey`` or
    ///   ``MigraineLogError/dataKeyUnavailable`` when its data key couldn't be had,
    ///   ``MigraineLogError/cannotSave`` when it couldn't be written, or `CancellationError` when it
    ///   was cancelled. A `CancellationError` can arrive after the entry was kept, so it doesn't
    ///   mean it wasn't.
    func append(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void>

    // The entry rather than its identifier: the identifier is sealed, and the start says which hour
    // to open, so a removal opens that hour's entries rather than the whole log.
    /// Removes `entry`, as work that runs when it is executed.
    ///
    /// The kept entry with the identifier of `entry` is removed, every copy of it when it was
    /// appended more than once. It is looked for among the entries that started in the same hour as
    /// `entry`, so pass the entry as it was appended or read back.
    ///
    /// - Parameter entry: The migraine to remove.
    /// - Returns: Work that removes the entry, and throws ``MigraineLogError/entryNotFound`` when no
    ///   kept entry has its identifier, ``MigraineLogError/cannotOpenStore`` when the store couldn't
    ///   be opened, ``MigraineLogError/missingDataKey``, ``MigraineLogError/wrongDataKey``,
    ///   ``MigraineLogError/cannotUnwrapDataKey`` or ``MigraineLogError/dataKeyUnavailable`` when its
    ///   data key couldn't be had or an entry that started in the same hour was sealed under
    ///   another, ``MigraineLogError/cannotFetch`` when it couldn't be read,
    ///   ``MigraineLogError/damagedEntry`` when an entry that started in the same hour was changed
    ///   after it was sealed, ``MigraineLogError/cannotSave`` when it couldn't be
    ///   written, or `CancellationError` when it was cancelled. Nothing is removed when it throws
    ///   one of the store's errors; a `CancellationError` can arrive after the entry was removed.
    func remove(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void>

    // The entry rather than its identifier, for the reason `remove` gives.
    /// Puts `triggers` in place of the kept entry's, as work that runs when it is executed.
    ///
    /// The kept entry with the identifier of `entry` keeps everything else it holds, every copy of it
    /// when it was appended more than once; it is looked for among the entries that started in the
    /// same hour as `entry`, so pass the entry as it was appended or read back.
    ///
    /// - Parameters:
    ///   - entry: The migraine to change.
    ///   - triggers: What the person says came before it.
    /// - Returns: Work that changes the entry's triggers, and throws ``MigraineLogError/entryNotFound``
    ///   when no kept entry has its identifier, ``MigraineLogError/cannotOpenStore`` when the store
    ///   couldn't be opened, ``MigraineLogError/missingDataKey``, ``MigraineLogError/wrongDataKey``,
    ///   ``MigraineLogError/cannotUnwrapDataKey`` or ``MigraineLogError/dataKeyUnavailable`` when its
    ///   data key couldn't be had or an entry that started in the same hour was sealed under
    ///   another, ``MigraineLogError/cannotFetch`` when it couldn't be read,
    ///   ``MigraineLogError/damagedEntry`` when an entry that started in the same hour was changed
    ///   after it was sealed, ``MigraineLogError/cannotSave`` when it couldn't be written, or
    ///   `CancellationError` when it was cancelled. Nothing changes when it throws one of the store's
    ///   errors; a `CancellationError` can arrive after the triggers changed.
    func updateTriggers(of entry: MigraineEntry, to triggers: Triggers) -> any AsynchronousUnitOfWork<Void>

    /// Removes every entry kept, as work that runs when it is executed.
    ///
    /// No entry is unsealed to be removed, so damaged entries go too. The store itself is still
    /// opened with its data key, so a store whose key is missing or wrong can't be cleared: this
    /// throws as opening it does.
    ///
    /// - Returns: Work that removes every entry or none, and throws
    ///   ``MigraineLogError/cannotOpenStore`` when the store couldn't be opened,
    ///   ``MigraineLogError/missingDataKey``, ``MigraineLogError/wrongDataKey``,
    ///   ``MigraineLogError/cannotUnwrapDataKey`` or ``MigraineLogError/dataKeyUnavailable`` when its
    ///   data key couldn't be had, ``MigraineLogError/cannotSave`` when it couldn't be written, or
    ///   `CancellationError` when it was cancelled. A `CancellationError` can arrive after the
    ///   entries were removed, so it doesn't mean they weren't.
    /// - Complexity: O(*n*) for the *n* entries kept.
    func removeAll() -> any AsynchronousUnitOfWork<Void>

    /// The kept entries that started within `interval`, as work that runs when it is executed.
    ///
    /// - Parameter interval: The span of time to read; an entry that started at its start or its
    ///   end is inside it.
    /// - Returns: Work that yields the entries earliest first, those that started at the same
    ///   moment in no set order, and throws ``MigraineLogError/cannotOpenStore`` when the store
    ///   couldn't be opened, ``MigraineLogError/missingDataKey``, ``MigraineLogError/wrongDataKey``,
    ///   ``MigraineLogError/cannotUnwrapDataKey`` or ``MigraineLogError/dataKeyUnavailable`` when
    ///   its data key couldn't be had, ``MigraineLogError/cannotFetch`` when it couldn't be read,
    ///   ``MigraineLogError/damagedEntry`` when an entry in the range was changed after it was
    ///   sealed, or `CancellationError` when it was cancelled.
    func entries(in interval: DateInterval) -> any AsynchronousUnitOfWork<[MigraineEntry]>
}

// SwiftData, as for the pressure history, so the log syncs through the CloudKit private database
// (MT-20) with no sync code of the app's own.
struct _MigraineLogStore: MigraineLogStore {
    private let handle: MigraineLogModelActorHandle

    /// A store kept in `storage`, its entries sealed under the key `dataKeys` gives; nothing is
    /// opened until the first call.
    init(_ storage: MigraineLogStorage, dataKeys: some MigraineLogDataKeySource) {
        handle = MigraineLogModelActorHandle(storage, dataKeys: dataKeys)
    }

    func append(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        return DeferredTask { try await handle.modelActor(for: .personLogged).append(entry) }
    }

    func remove(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        return DeferredTask { try await handle.modelActor(for: .background).remove(entry) }
    }

    func updateTriggers(of entry: MigraineEntry, to triggers: Triggers) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        return DeferredTask { try await handle.modelActor(for: .background).updateTriggers(of: entry, to: triggers) }
    }

    func removeAll() -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        return DeferredTask { try await handle.modelActor(for: .background).removeAll() }
    }

    func entries(in interval: DateInterval) -> any AsynchronousUnitOfWork<[MigraineEntry]> {
        let handle = handle
        return DeferredTask { try await handle.modelActor(for: .background).entries(in: interval) }
    }
}

extension Container {
    // Cached: the store holds its ModelContainer, and a second one over the same entries would be a
    // second store that the first one's entries never reach.
    /// The migraine log every screen resolves: kept in memory, under a key made with it, unless the
    /// app registers the file store in its place.
    public static let migraineLogStore = Factory(scope: .cached) {
        _MigraineLogStore(.inMemory, dataKeys: EphemeralDataKey()) as MigraineLogStore
    }

    // Cached for each URL: one ModelContainer per file is enough, and a second would open its own
    // SQLite connection over the same file. The cache is keyed by the URL value, so two spellings
    // of one file's URL get a store each.
    /// The migraine log kept in the file at a URL, which the app registers as
    /// ``migraineLogStore``; every resolution with the same URL gets the same store.
    ///
    /// Its entries are sealed under the data key ``/EnvelopeEncryption/DataKeyStore`` keeps
    /// (`Container.dataKeyStore`), the one the pressure history is sealed under, made the first
    /// time when none is kept and the store holds no sealed entries. The file, and the directories
    /// above it, are made when they don't exist, the store's directory and files are protected
    /// until the device's first unlock, and the files are left out of backups.
    public static let migraineLogFileStore = Factory(scope: .cached) { (url: URL) in
        _MigraineLogStore(.file(url), dataKeys: KeychainDataKey()) as MigraineLogStore
    }
}

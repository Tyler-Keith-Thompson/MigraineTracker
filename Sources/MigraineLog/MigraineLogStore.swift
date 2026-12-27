import Afluent
import DependencyInjection
import Foundation
import Mockable

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a MigraineLogError or, once cancelled, CancellationError.
/// Every migraine the person has logged, sealed and kept on the device, read back by time range,
/// with what came before it changed when the person says, and removed when it was logged by
/// mistake; and its records as they travel to and from the person's other devices.
///
/// Each entry is sealed with AES-256-GCM under the data key before it reaches the store; only the
/// hour it started in is kept in the clear, for range queries. Each change seals when it was made,
/// and a removal leaves a sealed tombstone, so the person's other devices keep the last change and
/// never bring a removed entry back.
///
/// Only keeping an entry, or records from another device, makes the data key. Every other call on
/// a log that holds no entry, while the device holds no key, answers as an empty log does (no
/// entries, ``MigraineLogError/entryNotFound``, or nothing to do) without making one.
@Mockable
public protocol MigraineLogStore: Sendable {
    /// A number that changes each time a call that can change what a read returns finishes, read
    /// without waiting: ``append(_:)``, ``remove(_:)``, ``updateTriggers(of:to:)``,
    /// ``updateStart(of:to:)``, ``updateKind(of:to:)``, ``removeAll()``,
    /// ``receive(_:)`` and ``removeRecordsUnderMissingKeys()``. A reader that keeps what it read
    /// with the revision it read first knows it is current while the revision is the same. It counts
    /// from the store's making, in this process alone, and never changes on a read or on marking
    /// records synced.
    var revision: Int { get }

    /// Keeps `entry`, as work that runs when it is executed.
    ///
    /// An entry is kept once, by its identifier. Appending one the log holds already changes nothing,
    /// whatever was changed in it since, and appending one that was removed leaves it removed. Either
    /// is looked for among the entries that started in the same hour as `entry`, so one whose start
    /// was moved to another hour since isn't found, and is kept again. A record in that hour that
    /// can't be opened never stops `entry` from being kept.
    ///
    /// The first entry makes the data key when the device holds none, even while the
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
    /// The kept entry with the identifier of `entry` is removed, every copy of it when the
    /// log holds more than one; its record holds its tombstone after, which no read gives back, so
    /// the removal reaches the person's other devices. It is looked for among the entries that
    /// started in the same hour as `entry`, so pass the entry as it was appended or read back.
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
    /// when the log holds more than one; it is looked for among the entries that started in the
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

    // The entry rather than its identifier, for the reason `remove` gives.
    /// Puts `start` in place of the kept entry's start, as work that runs when it is executed.
    ///
    /// The kept entry with the identifier of `entry` keeps everything else it holds, every copy of it
    /// when the log holds more than one, and is read back by its new start from then on; it is
    /// looked for among the entries that started in the same hour as `entry`, so pass the entry as it
    /// was appended or read back. The change reaches the person's other devices as one, the last
    /// change winning there.
    ///
    /// - Parameters:
    ///   - entry: The migraine to change.
    ///   - start: When the person says it started.
    /// - Returns: Work that changes the entry's start, and throws what ``updateTriggers(of:to:)``
    ///   throws, for the same reasons. Nothing changes when it throws one of the store's errors; a
    ///   `CancellationError` can arrive after the start changed.
    func updateStart(of entry: MigraineEntry, to start: Date) -> any AsynchronousUnitOfWork<Void>

    // The entry rather than its identifier, for the reason `remove` gives.
    /// Puts `kind` in place of the kept entry's kind, as work that runs when it is executed.
    ///
    /// The kept entry with the identifier of `entry` keeps everything else it holds, every copy of it
    /// when the log holds more than one; it is looked for among the entries that started in the
    /// same hour as `entry`, so pass the entry as it was appended or read back. The change reaches the
    /// person's other devices as one, the last change winning there.
    ///
    /// - Parameters:
    ///   - entry: The entry to change.
    ///   - kind: What kind of pain the person says it was.
    /// - Returns: Work that changes the entry's kind, and throws what ``updateTriggers(of:to:)``
    ///   throws, for the same reasons. Nothing changes when it throws one of the store's errors; a
    ///   `CancellationError` can arrive after the kind changed.
    func updateKind(of entry: MigraineEntry, to kind: PainKind) -> any AsynchronousUnitOfWork<Void>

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

    /// Up to `limit` records the person's other devices don't hold as they are kept here, as work
    /// that runs when it is executed: new ones, changed ones and tombstones, sealed as kept.
    ///
    /// - Parameter limit: The most records to give.
    /// - Returns: Work that yields the records, in no set order, and throws what
    ///   ``entries(in:)`` throws but ``MigraineLogError/damagedEntry``, or
    ///   ``MigraineLogError/cannotSave`` when a record kept before records were named couldn't be
    ///   given a name.
    func unsyncedRecords(limit: Int) -> any AsynchronousUnitOfWork<[MigraineLogRecord]>

    /// Marks each kept record that still holds what one of `records` holds as held by the person's
    /// other devices, as work that runs when it is executed; one changed since is left to go out
    /// again.
    ///
    /// - Parameter records: Records ``unsyncedRecords(limit:)`` gave, which the other devices now
    ///   hold.
    /// - Returns: Work that throws what ``entries(in:)`` throws but
    ///   ``MigraineLogError/damagedEntry``, or ``MigraineLogError/cannotSave`` when the store
    ///   couldn't be written.
    func markSynced(_ records: [MigraineLogRecord]) -> any AsynchronousUnitOfWork<Void>

    /// Keeps `records`, sent by another of the person's devices, as work that runs when it is
    /// executed.
    ///
    /// Merged by name: a record the store doesn't hold is kept as it came; of a record it holds,
    /// the version the last writer wins by stays, a tombstone over any entry, then the later change.
    /// A record that doesn't open is passed over. Each record's key must be held: the store opens
    /// each to merge it.
    ///
    /// - Parameter records: The records, in any order.
    /// - Returns: Work that keeps all of them or none, and throws what ``entries(in:)`` throws but
    ///   ``MigraineLogError/damagedEntry`` (a record sealed under a key this device doesn't hold
    ///   throwing ``MigraineLogError/wrongDataKey``), or ``MigraineLogError/cannotSave`` when the
    ///   store couldn't be written.
    func receive(_ records: [MigraineLogRecord]) -> any AsynchronousUnitOfWork<Void>

    /// Marks every record as one the person's other devices don't hold, as work that runs when it
    /// is executed, so each goes out again: to an iCloud account that never held them, say.
    ///
    /// - Returns: Work that throws what ``markSynced(_:)`` throws.
    func markAllUnsynced() -> any AsynchronousUnitOfWork<Void>

    /// Whether the log holds a record, an entry or a tombstone, sealed under a key this device
    /// doesn't hold, as work that runs when it is executed.
    ///
    /// Such a record opens on no call, and every call that reaches it throws
    /// ``MigraineLogError/missingDataKey`` or ``MigraineLogError/wrongDataKey``, until another of
    /// the person's devices shares its key. The answer is read afresh each time, so a key shared
    /// since counts; when it opens every record, the next call opens the store under it.
    ///
    /// - Returns: Work that yields the answer, and throws ``MigraineLogError/cannotOpenStore`` when
    ///   the store couldn't be opened, ``MigraineLogError/cannotFetch`` when its records' keys
    ///   couldn't be read, ``MigraineLogError/cannotUnwrapDataKey`` or
    ///   ``MigraineLogError/dataKeyUnavailable`` when the keys held couldn't be, or
    ///   `CancellationError` when it was cancelled.
    func holdsRecordsUnderMissingKeys() -> any AsynchronousUnitOfWork<Bool>

    /// Removes every record sealed under a key this device doesn't hold, then opens the log under
    /// the key it holds, making one when it holds none, as work that runs when it is executed.
    ///
    /// This is starting over on this device, which the person asks for: what is removed can't be
    /// opened here again. The key is made at once, as for an entry the person logs, even while the
    /// ``/EnvelopeEncryption/DataKeyCreationGate`` is held. Records under a key held stay. No
    /// tombstone is left, so nothing goes to the person's other devices or iCloud, and nothing is
    /// removed from the sync's inbox. Records still in the inbox open once their key is shared; the
    /// ones removed here come back only when the sync fetches the whole zone again from the start.
    /// Until it runs, the store and its records are left as they are.
    ///
    /// - Returns: Work that throws what ``holdsRecordsUnderMissingKeys()`` throws,
    ///   ``MigraineLogError/cannotSave`` when the store couldn't be written, which keeps every
    ///   record, ``MigraineLogError/dataKeyUnavailable`` or ``MigraineLogError/cannotUnwrapDataKey``
    ///   when the key couldn't be read or made, or `CancellationError` when it was cancelled. A
    ///   `CancellationError` can arrive after the records were removed, so it doesn't mean they
    ///   weren't. Running it again after a failure picks up where it stopped.
    /// - Complexity: O(*k*) store operations for the *k* keys the records are sealed under.
    func removeRecordsUnderMissingKeys() -> any AsynchronousUnitOfWork<Void>
}

// SwiftData, as for the pressure history; its own CloudKit mirroring stays off, as it would carry
// the hour in the clear and resolve conflicts by its own rule: the records travel sealed through
// the app's own sync instead, which reaches the store through the calls below.
struct _MigraineLogStore: MigraineLogStore {
    private let handle: MigraineLogModelActorHandle
    // Advanced after a call ends, whether it kept its change or failed, never before: a reader that
    // read the revision, then the log, while a write ran then holds an older revision than the
    // write's and reads again, rather than a newer one over what it read before.
    private let changes = StoreRevision()

    var revision: Int {
        changes.current
    }

    /// A store kept in `storage`, its entries sealed under the key `dataKeys` gives; nothing is
    /// opened until the first call.
    init(_ storage: MigraineLogStorage, dataKeys: some MigraineLogDataKeySource) {
        handle = MigraineLogModelActorHandle(storage, dataKeys: dataKeys)
    }

    func append(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            try await handle.modelActor(for: .personLogged).append(entry)
        }
    }

    func remove(_ entry: MigraineEntry) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            // An empty log, with no key to open it, holds no entry to remove.
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { throw MigraineLogError.entryNotFound }
            try await modelActor.remove(entry)
        }
    }

    func updateTriggers(of entry: MigraineEntry, to triggers: Triggers) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { throw MigraineLogError.entryNotFound }
            try await modelActor.updateTriggers(of: entry, to: triggers)
        }
    }

    func updateStart(of entry: MigraineEntry, to start: Date) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { throw MigraineLogError.entryNotFound }
            try await modelActor.updateStart(of: entry, to: start)
        }
    }

    func removeAll() -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { return }
            try await modelActor.removeAll()
        }
    }

    func entries(in interval: DateInterval) -> any AsynchronousUnitOfWork<[MigraineEntry]> {
        let handle = handle
        return DeferredTask { try await handle.modelActorWithoutMakingAKey()?.entries(in: interval) ?? [] }
    }

    func unsyncedRecords(limit: Int) -> any AsynchronousUnitOfWork<[MigraineLogRecord]> {
        let handle = handle
        return DeferredTask { try await handle.modelActorWithoutMakingAKey()?.unsyncedRecords(limit: limit) ?? [] }
    }

    func markSynced(_ records: [MigraineLogRecord]) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        return DeferredTask {
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { return }
            try await modelActor.markSynced(records)
        }
    }

    func receive(_ records: [MigraineLogRecord]) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        // A key of its own, as a write: the sync hands over only records under a key this device
        // holds, so opening never makes one for them.
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            try await handle.modelActor(for: .background).receive(records)
        }
    }

    func markAllUnsynced() -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        return DeferredTask {
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { return }
            try await modelActor.markAllUnsynced()
        }
    }

    func holdsRecordsUnderMissingKeys() -> any AsynchronousUnitOfWork<Bool> {
        let handle = handle
        return DeferredTask { try await handle.holdsRecordsUnderMissingKeys() }
    }

    func removeRecordsUnderMissingKeys() -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            try await handle.removeRecordsUnderMissingKeys()
        }
    }

    // Last, so the planted bugs that count occurrences in this file (scripts/mutants) keep theirs.
    func updateKind(of entry: MigraineEntry, to kind: PainKind) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { throw MigraineLogError.entryNotFound }
            try await modelActor.updateKind(of: entry, to: kind)
        }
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

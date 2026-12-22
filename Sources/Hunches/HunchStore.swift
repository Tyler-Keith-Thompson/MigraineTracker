import Afluent
import DependencyInjection
import Foundation
import Mockable

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a HunchStoreError or, once cancelled, CancellationError.
/// The hunches the person has written, sealed and kept on the device, changed and removed when they
/// say; and their records as they travel to and from the person's other devices.
///
/// A hunch is health data, as it says what the person thinks sets off their pain, so each is sealed
/// with AES-256-GCM under the data key the history and the log are sealed under. Each change seals
/// when it was made, and a removal leaves a sealed tombstone, so the person's other devices keep the
/// last change and never bring a removed hunch back.
///
/// Only keeping a hunch, or records from another device, makes the data key. Every other call on a
/// store that holds nothing, while the device holds no key, answers as an empty store does (no
/// hunches, ``HunchStoreError/hunchNotFound``, or nothing to do) without making one.
@Mockable
public protocol HunchStore: Sendable {
    /// A number that changes each time a call that can change what a read returns finishes, read
    /// without waiting: ``keep(_:)``, ``remove(_:)``, ``receive(_:)`` and
    /// ``removeRecordsUnderMissingKeys()``, whether they kept their change or failed. A reader that
    /// keeps what it read with the revision it read first knows it is current while the revision is
    /// the same. It counts from the store's making, in this process alone.
    var revision: Int { get }

    /// Every hunch kept, as work that runs when it is executed.
    ///
    /// - Returns: Work that yields the hunches in the order they were first kept on this device, and
    ///   throws ``HunchStoreError/cannotOpenStore`` when the store couldn't be read,
    ///   ``HunchStoreError/missingDataKey``, ``HunchStoreError/wrongDataKey``,
    ///   ``HunchStoreError/cannotUnwrapDataKey`` or ``HunchStoreError/dataKeyUnavailable`` when a key
    ///   couldn't be had, ``HunchStoreError/damagedHunch`` when a hunch was changed after it was
    ///   sealed, or `CancellationError` when it was cancelled.
    func hunches() -> any AsynchronousUnitOfWork<[Hunch]>

    /// Keeps `hunch` in place of the one kept with its identifier, or as a new one when none is, as
    /// work that runs when it is executed.
    ///
    /// The first hunch makes the data key when the device holds none, even while the
    /// ``/EnvelopeEncryption/DataKeyCreationGate`` is held: the person's own rule never waits for
    /// another of their devices.
    ///
    /// - Parameter hunch: The hunch to keep.
    /// - Returns: Work that keeps it, and throws what ``hunches()`` throws, or
    ///   ``HunchStoreError/cannotSave`` when it couldn't be sealed or written. Nothing changes when
    ///   it throws one of the store's errors; a `CancellationError` can arrive after the hunch was
    ///   kept.
    func keep(_ hunch: Hunch) -> any AsynchronousUnitOfWork<Void>

    /// Removes the hunch kept with the identifier `id`, as work that runs when it is executed.
    ///
    /// Its record holds its tombstone after, which no read gives back, so the removal reaches the
    /// person's other devices.
    ///
    /// - Parameter id: The identifier of the hunch to remove.
    /// - Returns: Work that removes it, and throws ``HunchStoreError/hunchNotFound`` when no hunch
    ///   kept has the identifier, what ``hunches()`` throws, or ``HunchStoreError/cannotSave`` when
    ///   the store couldn't be written. Nothing is removed when it throws one of the store's errors.
    func remove(_ id: UUID) -> any AsynchronousUnitOfWork<Void>

    /// Up to `limit` records the person's other devices don't hold as they are kept here, as work
    /// that runs when it is executed: new ones, changed ones and tombstones, sealed as kept.
    ///
    /// - Parameter limit: The most records to give.
    /// - Returns: Work that yields the records, in the order kept, and throws what ``hunches()``
    ///   throws but ``HunchStoreError/damagedHunch``.
    func unsyncedRecords(limit: Int) -> any AsynchronousUnitOfWork<[HunchRecord]>

    /// Marks each kept record that still holds what one of `records` holds as held by the person's
    /// other devices, as work that runs when it is executed; one changed since is left to go out
    /// again.
    ///
    /// - Parameter records: Records ``unsyncedRecords(limit:)`` gave, which the other devices now
    ///   hold.
    /// - Returns: Work that throws what ``unsyncedRecords(limit:)`` throws, or
    ///   ``HunchStoreError/cannotSave`` when the store couldn't be written.
    func markSynced(_ records: [HunchRecord]) -> any AsynchronousUnitOfWork<Void>

    /// Keeps `records`, sent by another of the person's devices, as work that runs when it is
    /// executed.
    ///
    /// Merged by name: a record the store doesn't hold is kept as it came; of a record it holds, the
    /// version the last writer wins by stays, a tombstone over any hunch, then the later change. A
    /// record that doesn't open is passed over. Each record's key must be held: the store opens each
    /// to merge it.
    ///
    /// - Parameter records: The records, in any order.
    /// - Returns: Work that keeps all of them or none, and throws what ``hunches()`` throws but
    ///   ``HunchStoreError/damagedHunch`` (a record sealed under a key this device doesn't hold
    ///   throwing ``HunchStoreError/wrongDataKey``), or ``HunchStoreError/cannotSave`` when the store
    ///   couldn't be written.
    func receive(_ records: [HunchRecord]) -> any AsynchronousUnitOfWork<Void>

    /// Marks every record as one the person's other devices don't hold, as work that runs when it is
    /// executed, so each goes out again: to an iCloud account that never held them, say.
    ///
    /// - Returns: Work that throws what ``markSynced(_:)`` throws.
    func markAllUnsynced() -> any AsynchronousUnitOfWork<Void>

    /// Whether the store holds a record, a hunch or a tombstone, sealed under a key this device
    /// doesn't hold, as work that runs when it is executed.
    ///
    /// Such a record opens on no call, and every call that reaches it throws
    /// ``HunchStoreError/missingDataKey`` or ``HunchStoreError/wrongDataKey``, until another of the
    /// person's devices shares its key. The answer is read afresh each time, so a key shared since
    /// counts; when it opens every record, the next call opens the store under it.
    ///
    /// - Returns: Work that yields the answer, and throws ``HunchStoreError/cannotOpenStore`` when
    ///   the store couldn't be read, ``HunchStoreError/cannotUnwrapDataKey`` or
    ///   ``HunchStoreError/dataKeyUnavailable`` when the keys held couldn't be, or
    ///   `CancellationError` when it was cancelled.
    func holdsRecordsUnderMissingKeys() -> any AsynchronousUnitOfWork<Bool>

    /// Removes every record sealed under a key this device doesn't hold, then opens the store under
    /// the key it holds, making one when it holds none, as work that runs when it is executed.
    ///
    /// This is starting over on this device, which the person asks for: what is removed can't be
    /// opened here again. The key is made at once, as for a hunch the person writes, even while the
    /// ``/EnvelopeEncryption/DataKeyCreationGate`` is held. Records under a key held stay. No
    /// tombstone is left, so nothing goes to the person's other devices or iCloud.
    ///
    /// - Returns: Work that throws what ``holdsRecordsUnderMissingKeys()`` throws,
    ///   ``HunchStoreError/cannotSave`` when the store couldn't be written, which keeps every
    ///   record, ``HunchStoreError/dataKeyUnavailable`` or ``HunchStoreError/cannotUnwrapDataKey``
    ///   when the key couldn't be read or made, or `CancellationError` when it was cancelled.
    func removeRecordsUnderMissingKeys() -> any AsynchronousUnitOfWork<Void>
}

struct _HunchStore: HunchStore {
    private let records: SealedHunches
    // Advanced after a call ends, whether it kept its change or failed, never before: a reader that
    // read the revision, then the hunches, while a write ran then holds an older revision than the
    // write's and reads again, rather than a newer one over what it read before.
    private let changes = StoreRevision()

    var revision: Int {
        changes.current
    }

    /// A store kept in `storage`, its hunches sealed under the key `dataKeys` gives; nothing is read
    /// until the first call.
    init(_ storage: HunchStorage, dataKeys: some HunchDataKeySource) {
        records = SealedHunches(storage, dataKeys: dataKeys)
    }

    func hunches() -> any AsynchronousUnitOfWork<[Hunch]> {
        let records = records
        return DeferredTask { try await records.hunches() }
    }

    func keep(_ hunch: Hunch) -> any AsynchronousUnitOfWork<Void> {
        let records = records
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            try await records.keep(hunch)
        }
    }

    func remove(_ id: UUID) -> any AsynchronousUnitOfWork<Void> {
        let records = records
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            try await records.remove(id)
        }
    }

    func unsyncedRecords(limit: Int) -> any AsynchronousUnitOfWork<[HunchRecord]> {
        let records = records
        return DeferredTask { try await records.unsyncedRecords(limit: limit) }
    }

    func markSynced(_ synced: [HunchRecord]) -> any AsynchronousUnitOfWork<Void> {
        let records = records
        return DeferredTask { try await records.markSynced(synced) }
    }

    func receive(_ received: [HunchRecord]) -> any AsynchronousUnitOfWork<Void> {
        let records = records
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            try await records.receive(received)
        }
    }

    func markAllUnsynced() -> any AsynchronousUnitOfWork<Void> {
        let records = records
        return DeferredTask { try await records.markAllUnsynced() }
    }

    func holdsRecordsUnderMissingKeys() -> any AsynchronousUnitOfWork<Bool> {
        let records = records
        return DeferredTask { try await records.holdsRecordsUnderMissingKeys() }
    }

    func removeRecordsUnderMissingKeys() -> any AsynchronousUnitOfWork<Void> {
        let records = records
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            try await records.removeRecordsUnderMissingKeys()
        }
    }
}

extension Container {
    // Cached: the store in memory holds the hunches, and a second one would hold others.
    /// The hunches every screen resolves: kept in memory, under a key made with it, unless the app
    /// registers the file store in its place.
    public static let hunchStore = Factory(scope: .cached) {
        _HunchStore(.inMemory, dataKeys: EphemeralDataKey()) as HunchStore
    }

    // Cached for each URL: two stores over one file could write over each other.
    /// The hunches kept in the file at a URL, which the app registers as ``hunchStore``; every
    /// resolution with the same URL gets the same store.
    ///
    /// They are sealed under the data key ``/EnvelopeEncryption/DataKeyStore`` keeps
    /// (`Container.dataKeyStore`), the one the history and the migraine log are sealed under, made
    /// the first time when none is kept and the store holds no sealed hunch. The file, and the
    /// directories above it, are made when they don't exist, and the file is protected until the
    /// device's first unlock and left out of backups.
    public static let hunchFileStore = Factory(scope: .cached) { (url: URL) in
        _HunchStore(.file(url), dataKeys: KeychainDataKey()) as HunchStore
    }
}

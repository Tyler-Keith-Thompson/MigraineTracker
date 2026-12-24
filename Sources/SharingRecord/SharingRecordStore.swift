public import Afluent
import DependencyInjection
public import Foundation
import Mockable

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a SharingRecordError or, once cancelled, CancellationError.
/// The record of what Headfront has shared: each item a destination took, as it was sent, kept on
/// this device alone.
///
/// Each item is sealed with AES-256-GCM under the data key the person's records are sealed under,
/// and the file is protected until the device's first unlock and left out of backups. Nothing syncs
/// it to the person's other devices. It keeps the items sent in the last 30 days, the oldest going
/// first past each cap: 2,000 usage events and log lines together, the newest 200 sends of
/// performance data and the newest 3,000 feature flag checks (`SharingRecordRetention`).
///
/// Reading or deleting a record that holds nothing makes no key; recording the first item makes
/// one when none is kept, as the app's own records do, waiting in memory while another of the
/// person's devices may still share theirs.
@Mockable
public protocol SharingRecordStore: Sendable {
    /// Records `items`, each sent and taken by its destination, as work that runs when it is
    /// executed.
    ///
    /// The items are recorded before anything can fail: when the key can't be had or the file
    /// can't be written for now, they wait in memory, are read back with the rest, and the next
    /// call writes them. An item with the ``SharedItem/id`` of one recorded before, as an event a
    /// destination took again, is kept once, as it was first recorded.
    ///
    /// - Parameter items: The items, in the order they were sent.
    /// - Returns: Work that writes them, and throws ``SharingRecordError/cannotRead`` when the file
    ///   couldn't be read, ``SharingRecordError/dataKeyUnavailable`` when the key couldn't be had,
    ///   ``SharingRecordError/cannotSave`` when the file couldn't be written, or `CancellationError`
    ///   when it was cancelled.
    func record(_ items: [SharedItem]) -> any AsynchronousUnitOfWork<Void>

    /// Every item sent in the last 30 days, newest first, each kind held to its cap, as work that
    /// runs when it is executed.
    ///
    /// - Returns: Work that yields the items, and throws ``SharingRecordError/cannotRead`` when the
    ///   file couldn't be read, ``SharingRecordError/dataKeyUnavailable`` when the keys held
    ///   couldn't be read for now, or `CancellationError` when it was cancelled.
    func items() -> any AsynchronousUnitOfWork<[SharedItem]>

    /// Deletes every item recorded, as work that runs when it is executed.
    ///
    /// - Returns: Work that deletes them, and throws ``SharingRecordError/cannotSave`` when the file
    ///   couldn't be removed, or `CancellationError` when it was cancelled.
    func removeAll() -> any AsynchronousUnitOfWork<Void>
}

struct _SharingRecordStore: SharingRecordStore {
    private let record: SealedSharingRecord

    /// A store kept in `storage`, its items sealed under the keys `keys` gives; nothing is read until
    /// the first call.
    init(_ storage: SharingRecordStorage, keys: some SharingRecordKeys) {
        record = SealedSharingRecord(storage, keys: keys)
    }

    // The time is read as each call runs, as the other stores read theirs: it decides only which
    // items are old enough to go, and an item's own time is the destination's answer's.
    func record(_ items: [SharedItem]) -> any AsynchronousUnitOfWork<Void> {
        let record = record
        return DeferredTask { try await record.record(items, now: Date()) }
    }

    func items() -> any AsynchronousUnitOfWork<[SharedItem]> {
        let record = record
        return DeferredTask { try await record.items(now: Date()) }
    }

    func removeAll() -> any AsynchronousUnitOfWork<Void> {
        let record = record
        return DeferredTask { try await record.removeAll() }
    }
}

extension Container {
    // Cached: the store in memory holds the items, and a second one would hold others.
    /// The record every destination writes to and the settings read: kept in memory, under a key
    /// made with it, unless the app registers the file store in its place.
    public static let sharingRecordStore = Factory(scope: .cached) {
        _SharingRecordStore(.inMemory, keys: EphemeralKeys()) as SharingRecordStore
    }

    // Cached for each URL: two stores over one file could write over each other.
    /// The record kept in the file at a URL, which the app registers as ``sharingRecordStore``;
    /// every resolution with the same URL gets the same store.
    ///
    /// Its items are sealed under the data keys ``/EnvelopeEncryption/DataKeyStore`` keeps
    /// (`Container.dataKeyStore`). The file, and the directories above it, are made when they don't
    /// exist, and the file is protected until the device's first unlock and left out of backups.
    public static let sharingRecordFileStore = Factory(scope: .cached) { (url: URL) in
        _SharingRecordStore(.file(url), keys: KeychainKeys()) as SharingRecordStore
    }
}

import Afluent
// PressureReading comes from BarometerService for now; it may move to a model module of its own
// once the forecast service (MT-26) needs it too.
import BarometerService
import DependencyInjection
import Foundation
import Mockable

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a PressureHistoryError or, once cancelled, CancellationError.
/// Every pressure reading the app has taken, sealed and kept on the device, and read back by time
/// range.
///
/// Each reading is sealed with AES-256-GCM under the data key before it reaches the store; only
/// the hour it was taken in is kept in the clear, for range queries.
@Mockable
public protocol PressureHistoryStore: Sendable {
    /// Keeps `readings`, as work that runs when it is executed.
    ///
    /// Every reading is kept, a duplicate of one already kept included.
    ///
    /// - Parameter readings: The readings to keep, in any order; none is a no-op.
    /// - Returns: Work that keeps all the readings or none of them, and throws
    ///   ``PressureHistoryError/cannotOpenStore`` when the store couldn't be opened,
    ///   ``PressureHistoryError/missingDataKey``, ``PressureHistoryError/wrongDataKey``,
    ///   ``PressureHistoryError/cannotUnwrapDataKey`` or
    ///   ``PressureHistoryError/dataKeyUnavailable`` when its data key couldn't be had,
    ///   ``PressureHistoryError/cannotSave`` when it couldn't be written, or `CancellationError`
    ///   when it was cancelled. A `CancellationError` can arrive after the readings were kept, so
    ///   it doesn't mean they weren't.
    func append(_ readings: [PressureReading]) -> any AsynchronousUnitOfWork<Void>

    /// The kept readings taken within `interval`, as work that runs when it is executed.
    ///
    /// - Parameter interval: The span of time to read; a reading taken at its start or its end
    ///   is inside it.
    /// - Returns: Work that yields the readings oldest first, those taken at the same moment in
    ///   no set order, and throws ``PressureHistoryError/cannotOpenStore`` when the store couldn't
    ///   be opened, ``PressureHistoryError/missingDataKey``,
    ///   ``PressureHistoryError/wrongDataKey``, ``PressureHistoryError/cannotUnwrapDataKey`` or
    ///   ``PressureHistoryError/dataKeyUnavailable`` when its data key couldn't be had, ``PressureHistoryError/cannotFetch`` when it couldn't be
    ///   read, ``PressureHistoryError/damagedReading`` when a reading in the range was changed
    ///   after it was sealed, or `CancellationError` when it was cancelled.
    func readings(in interval: DateInterval) -> any AsynchronousUnitOfWork<[PressureReading]>
}

// SwiftData rather than SQLite (GRDB, or SQLite by hand): the history will sync through the
// CloudKit private database (MT-20), which SwiftData does with a ModelConfiguration and no sync
// code of the app's own. GRDB would need a CloudKit sync layer written and tested here. Rejected
// for sealing: SQLCipher over the whole file, which is third-party, doesn't fit SwiftData, and
// would leave the synced records in the clear.
struct _PressureHistoryStore: PressureHistoryStore {
    private let handle: PressureHistoryModelActorHandle

    /// A store kept in `storage`, its readings sealed under the key `dataKeys` gives; nothing is
    /// opened until the first call.
    init(_ storage: PressureHistoryStorage, dataKeys: some PressureHistoryDataKeySource) {
        handle = PressureHistoryModelActorHandle(storage, dataKeys: dataKeys)
    }

    func append(_ readings: [PressureReading]) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        return DeferredTask { try await handle.modelActor().append(readings) }
    }

    func readings(in interval: DateInterval) -> any AsynchronousUnitOfWork<[PressureReading]> {
        let handle = handle
        return DeferredTask { try await handle.modelActor().readings(in: interval) }
    }
}

extension Container {
    // Cached: the store holds its ModelContainer, and a second one over the same readings would
    // be a second store that the first one's readings never reach.
    /// The pressure history every screen resolves: kept in memory, under a key made with it, unless
    /// the app registers the file store in its place.
    public static let pressureHistoryStore = Factory(scope: .cached) {
        _PressureHistoryStore(.inMemory, dataKeys: EphemeralDataKey()) as PressureHistoryStore
    }

    // Cached for each URL: the store holds its ModelContainer, and one per URL is enough; a
    // second would open its own SQLite connection over the same file. The cache is keyed by the
    // URL value, so two spellings of one file's URL get a store each.
    /// The pressure history kept in the file at a URL, which the app registers as
    /// ``pressureHistoryStore``; every resolution with the same URL gets the same store.
    ///
    /// Its readings are sealed under the data key ``/EnvelopeEncryption/DataKeyStore`` keeps
    /// (`Container.dataKeyStore`), made the first time the store holds no sealed readings. A store
    /// written before readings were sealed is rewritten sealed the first time it is opened. The
    /// file, and the directories above it, are made when they don't exist, the store's directory
    /// and files are protected until the device's first unlock, and the files are left out of
    /// backups.
    public static let pressureHistoryFileStore = Factory(scope: .cached) { (url: URL) in
        _PressureHistoryStore(.file(url), dataKeys: KeychainDataKey()) as PressureHistoryStore
    }
}

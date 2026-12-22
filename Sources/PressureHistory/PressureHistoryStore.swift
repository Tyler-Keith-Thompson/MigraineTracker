import Afluent
// PressureReading comes from BarometerService, where every source's reading is defined, the
// forecast's included; a model module of its own would hold nothing else.
import BarometerService
import DependencyInjection
import Foundation
import Mockable

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a PressureHistoryError or, once cancelled, CancellationError.
/// Every pressure reading the app has taken, sealed and kept on the device, and read back by time
/// range; the barometer's, once more than 90 days old, kept as hourly summaries.
///
/// A reading from the weather source keeps the rest of the hour's weather with it
/// (``/BarometerService/PressureReading/conditions``) and the hour's air quality
/// (``/BarometerService/PressureReading/airQuality``), and reads back with them; one kept before the
/// app asked the source for more than the pressure reads back without either, and one kept before
/// it asked about the air without the air quality.
///
/// Each reading and summary is sealed with AES-256-GCM under the data key before it reaches the
/// store, its weather conditions and air quality included; only the hour it was taken in is kept in the clear, for
/// range queries. Records travel to and from the person's other devices as they are kept, sealed.
///
/// Only keeping readings, or records from another device, makes the data key. Every other call on a
/// history that holds no reading or summary, while the device holds no key, answers as an empty
/// history does (none, ``PressureHistoryCompaction/unchanged``, or nothing to do) without making one.
@Mockable
public protocol PressureHistoryStore: Sendable {
    /// A number that changes each time a call that can change what a read returns finishes, read
    /// without waiting: ``append(_:)``, ``receive(_:)``, ``removeAll()``,
    /// ``removeRecordsUnderMissingKeys()``, and ``compact(now:)`` when it changed something. A
    /// reader that keeps what it read with the revision it read first knows it is current while the
    /// revision is the same. It counts from the store's making, in this process alone, and never
    /// changes on a read or on marking records synced.
    var revision: Int { get }

    /// Keeps `readings`, as work that runs when it is executed.
    ///
    /// Every reading is kept, a duplicate of one already kept included. The history holds what was
    /// measured, never a forecast, so a list holding one is refused whole.
    ///
    /// - Parameter readings: The readings to keep, in any order; none is a no-op.
    /// - Returns: Work that keeps all the readings or none of them, and throws
    ///   ``PressureHistoryError/forecastNotKept`` when one of them is a forecast, before the store is
    ///   opened, ``PressureHistoryError/cannotOpenStore`` when the store couldn't be opened,
    ///   ``PressureHistoryError/missingDataKey``, ``PressureHistoryError/wrongDataKey``,
    ///   ``PressureHistoryError/cannotUnwrapDataKey`` or
    ///   ``PressureHistoryError/dataKeyUnavailable`` when its data key couldn't be had,
    ///   ``PressureHistoryError/cannotSave`` when it couldn't be written, or `CancellationError`
    ///   when it was cancelled. A `CancellationError` can arrive after the readings were kept, so
    ///   it doesn't mean they weren't.
    func append(_ readings: [PressureReading]) -> any AsynchronousUnitOfWork<Void>

    /// The kept readings taken within `interval`, each hourly summary of an hour starting within
    /// it as one reading at the hour's mean, as work that runs when it is executed.
    ///
    /// ``entries(in:)`` gives the same entries, with each summary's lowest, highest and count.
    ///
    /// - Parameter interval: The span of time to read; a reading taken at its start or its end
    ///   is inside it.
    /// - Returns: Work that yields the readings oldest first, those taken at the same moment in no
    ///   set order, and throws what ``entries(in:)`` throws.
    func readings(in interval: DateInterval) -> any AsynchronousUnitOfWork<[PressureReading]>

    /// The kept readings taken within `interval`, and the hourly summaries of hours that start
    /// within it, together, as work that runs when it is executed.
    ///
    /// The range is read a day of hours at a time, so other calls on the store go through between
    /// days, and a cancelled read stops at the next day. A record changed after it was sealed is
    /// left out, and logged, rather than failing the range.
    ///
    /// - Parameter interval: The span of time to read; an entry at its start or its end is inside
    ///   it.
    /// - Returns: Work that yields the entries oldest first, a summary at its hour's start and
    ///   those at the same moment in no set order, and throws
    ///   ``PressureHistoryError/cannotOpenStore`` when the store couldn't be opened,
    ///   ``PressureHistoryError/missingDataKey``, ``PressureHistoryError/wrongDataKey``,
    ///   ``PressureHistoryError/cannotUnwrapDataKey`` or
    ///   ``PressureHistoryError/dataKeyUnavailable`` when its data key couldn't be had (a record
    ///   in the range sealed under another key included), ``PressureHistoryError/cannotFetch``
    ///   when it couldn't be read, or `CancellationError` when it was cancelled.
    func entries(in interval: DateInterval) -> any AsynchronousUnitOfWork<[PressureHistoryEntry]>

    /// Keeps the history within charter D10's bounds, as work that runs when it is executed: at
    /// most one reading a minute of each source, and the barometer's readings summed up by the
    /// hour once the hour is more than 90 days before `now`.
    ///
    /// Every hour's readings are thinned to the earliest of each source's minute. Then each hour
    /// that ended 90 days or more before `now` keeps the barometer's readings as one
    /// ``HourlyPressure``, their mean, lowest, highest and count, merged with any summary kept for
    /// the hour already. The weather source's readings stay as they were taken. A run changes only
    /// what breaks those rules, so running it again with the same `now` changes nothing. The
    /// history is worked through a day of hours at a time, each day saved as it is done, so a run
    /// cancelled or failing part way keeps the days it finished. Damaged records are left as they
    /// are, and so are readings and summaries whose pressures aren't finite, which no summary takes
    /// in. Of readings of one source taken at the same moment, the one kept has weather conditions
    /// over none, then air quality over none, then the lowest pressure, then a location over none,
    /// then the lowest latitude, then the lowest longitude, then the lowest of each condition in
    /// turn, then of each air quality value, one over none.
    ///
    /// - Parameter now: The time the 90 days count back from.
    /// - Returns: Work that yields what the run changed, and throws
    ///   ``PressureHistoryError/cannotOpenStore``, the data key's errors and
    ///   ``PressureHistoryError/cannotFetch`` as ``entries(in:)`` does,
    ///   ``PressureHistoryError/cannotSave`` when a day's changes couldn't be written, or
    ///   `CancellationError` when it was cancelled.
    /// - Complexity: O(*n*) for the *n* records kept.
    func compact(now: Date) -> any AsynchronousUnitOfWork<PressureHistoryCompaction>

    /// Removes every reading and hourly summary kept, as work that runs when it is executed.
    ///
    /// No record is unsealed to be removed, so damaged records and those of a source this version
    /// doesn't know go too. The store itself is still opened with its data key, so a store whose
    /// key is missing or wrong can't be cleared: this throws as opening it does.
    ///
    /// - Returns: Work that removes every reading, then every summary, and throws
    ///   ``PressureHistoryError/cannotOpenStore`` when the store couldn't be opened,
    ///   ``PressureHistoryError/missingDataKey``, ``PressureHistoryError/wrongDataKey``,
    ///   ``PressureHistoryError/cannotUnwrapDataKey`` or
    ///   ``PressureHistoryError/dataKeyUnavailable`` when its data key couldn't be had,
    ///   ``PressureHistoryError/cannotSave`` when it couldn't be written, which keeps the summaries
    ///   and, unless they were removed first, the readings, or `CancellationError` when it was
    ///   cancelled. A `CancellationError` can arrive after the records were removed, so it doesn't
    ///   mean they weren't.
    /// - Complexity: O(*n*) for the *n* records kept.
    func removeAll() -> any AsynchronousUnitOfWork<Void>

    /// Up to `limit` records the person's other devices don't hold, as work that runs when it is
    /// executed: readings and hourly summaries sealed as kept, readings first.
    ///
    /// - Parameter limit: The most records to give.
    /// - Returns: Work that yields the records, and throws ``PressureHistoryError/cannotOpenStore``
    ///   and the data key's errors as ``entries(in:)`` does, ``PressureHistoryError/cannotFetch``
    ///   when it couldn't be read, ``PressureHistoryError/cannotSave`` when a record kept before
    ///   records were named couldn't be given a name, or `CancellationError` when it was cancelled.
    func unsyncedRecords(limit: Int) -> any AsynchronousUnitOfWork<[PressureHistoryRecord]>

    /// Marks each kept record named as one of `records` as held by the person's other devices, as
    /// work that runs when it is executed.
    ///
    /// - Parameter records: Records ``unsyncedRecords(limit:)`` gave, which the other devices now
    ///   hold.
    /// - Returns: Work that throws what ``unsyncedRecords(limit:)`` throws.
    func markSynced(_ records: [PressureHistoryRecord]) -> any AsynchronousUnitOfWork<Void>

    /// Keeps `records`, sent by another of the person's devices, as work that runs when it is
    /// executed.
    ///
    /// Merged by name: a record the store holds already is kept once, and marked as held by the
    /// other devices, so ``unsyncedRecords(limit:)`` no longer gives it. A summary of an hour that
    /// holds barometer readings or a summary here already, and a barometer reading of an hour that
    /// holds a summary here already, are passed over, so no reading is counted twice; the records
    /// here that held the hour stay as they were. Compaction thins and sums up what is kept as it
    /// does any reading. Each record's key must be held.
    ///
    /// - Parameter records: The records, in any order.
    /// - Returns: Work that keeps all of them or none, and throws what ``unsyncedRecords(limit:)``
    ///   throws, ``PressureHistoryError/wrongDataKey`` when a record is sealed under a key this
    ///   device doesn't hold.
    func receive(_ records: [PressureHistoryRecord]) -> any AsynchronousUnitOfWork<Void>

    /// Marks every record as one the person's other devices don't hold, as work that runs when it
    /// is executed, so each goes out again: to an iCloud account that never held them, say.
    ///
    /// - Returns: Work that throws what ``unsyncedRecords(limit:)`` throws.
    /// - Complexity: O(*n*) for the *n* records kept.
    func markAllUnsynced() -> any AsynchronousUnitOfWork<Void>

    /// Whether the history holds a reading or summary sealed under a key this device doesn't hold,
    /// as work that runs when it is executed.
    ///
    /// Such a record opens on no call, and every call that reaches it throws
    /// ``PressureHistoryError/missingDataKey`` or ``PressureHistoryError/wrongDataKey``, until
    /// another of the person's devices shares its key. The answer is read afresh each time, so a
    /// key shared since counts; when it opens every record, the next call opens the store under it.
    ///
    /// - Returns: Work that yields the answer, and throws ``PressureHistoryError/cannotOpenStore``
    ///   when the store couldn't be opened, ``PressureHistoryError/cannotFetch`` when its records'
    ///   keys couldn't be read, ``PressureHistoryError/cannotUnwrapDataKey`` or
    ///   ``PressureHistoryError/dataKeyUnavailable`` when the keys held couldn't be, or
    ///   `CancellationError` when it was cancelled.
    func holdsRecordsUnderMissingKeys() -> any AsynchronousUnitOfWork<Bool>

    /// Removes every reading and summary sealed under a key this device doesn't hold, then opens the
    /// history under the key it holds, making one when it holds none, as work that runs when it is
    /// executed.
    ///
    /// This is starting over on this device, which the person asks for: what is removed can't be
    /// opened here again. The key is made at once, as for an entry the person logs, even while the
    /// ``/EnvelopeEncryption/DataKeyCreationGate`` is held. Records under a key held stay, and
    /// nothing is removed from the person's other devices, iCloud or the sync's inbox. Records still
    /// in the inbox open once their key is shared; the ones removed here come back only when the
    /// sync fetches the whole zone again from the start. Until it runs, the store and its records
    /// are left as they are.
    ///
    /// - Returns: Work that throws what ``holdsRecordsUnderMissingKeys()`` throws,
    ///   ``PressureHistoryError/cannotSave`` when the store couldn't be written, which keeps every
    ///   record, ``PressureHistoryError/dataKeyUnavailable`` or
    ///   ``PressureHistoryError/cannotUnwrapDataKey`` when the key couldn't be read or made, or
    ///   `CancellationError` when it was cancelled. A `CancellationError` can arrive after the
    ///   records were removed, so it doesn't mean they weren't. Running it again after a failure
    ///   picks up where it stopped.
    /// - Complexity: O(*k*) store operations for the *k* keys the records are sealed under.
    func removeRecordsUnderMissingKeys() -> any AsynchronousUnitOfWork<Void>
}

// SwiftData rather than SQLite (GRDB, or SQLite by hand): a model and a predicate on the clear hour
// are all the store needs, with no SQL of the app's own. Its own CloudKit mirroring stays off, as it
// would carry the hour in the clear; records travel sealed through the app's own sync, through the
// calls below. Rejected for sealing: SQLCipher over the whole file, which is third-party, doesn't
// fit SwiftData, and would leave the synced records in the clear.
struct _PressureHistoryStore: PressureHistoryStore {
    private let handle: PressureHistoryModelActorHandle
    // Advanced after a call ends, whether it kept its change or failed part way, never before: a
    // reader that read the revision, then the history, while a write ran then holds an older
    // revision than the write's and reads again, rather than a newer one over what it read before.
    private let changes = StoreRevision()

    var revision: Int {
        changes.current
    }

    /// A store kept in `storage`, its readings sealed under the key `dataKeys` gives; nothing is
    /// opened until the first call.
    init(_ storage: PressureHistoryStorage, dataKeys: some PressureHistoryDataKeySource) {
        handle = PressureHistoryModelActorHandle(storage, dataKeys: dataKeys)
    }

    func append(_ readings: [PressureReading]) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        let changes = changes
        return DeferredTask {
            // Checked before the store is opened, so the refusal doesn't wait on the disk or the
            // Keychain, and is the same whatever state they're in.
            guard !readings.contains(where: { $0.source == .forecast }) else {
                throw PressureHistoryError.forecastNotKept
            }
            defer { changes.advance() }
            try await handle.modelActor().append(readings)
        }
    }

    func readings(in interval: DateInterval) -> any AsynchronousUnitOfWork<[PressureReading]> {
        let handle = handle
        return DeferredTask { try await handle.modelActorWithoutMakingAKey()?.entries(in: interval).map(\.reading) ?? [] }
    }

    func entries(in interval: DateInterval) -> any AsynchronousUnitOfWork<[PressureHistoryEntry]> {
        let handle = handle
        return DeferredTask { try await handle.modelActorWithoutMakingAKey()?.entries(in: interval) ?? [] }
    }

    func compact(now: Date) -> any AsynchronousUnitOfWork<PressureHistoryCompaction> {
        let handle = handle
        let changes = changes
        return DeferredTask {
            do {
                let compaction = try await handle.modelActorWithoutMakingAKey()?.compact(now: now) ?? .unchanged
                // A run that changed nothing reads back the same history, so readers keep theirs.
                if compaction != .unchanged { changes.advance() }
                return compaction
            } catch {
                // A run that failed part way keeps the days it finished.
                changes.advance()
                throw error
            }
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

    func unsyncedRecords(limit: Int) -> any AsynchronousUnitOfWork<[PressureHistoryRecord]> {
        let handle = handle
        return DeferredTask { try await handle.modelActorWithoutMakingAKey()?.unsyncedRecords(limit: limit) ?? [] }
    }

    func markSynced(_ records: [PressureHistoryRecord]) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        return DeferredTask {
            guard let modelActor = try await handle.modelActorWithoutMakingAKey() else { return }
            try await modelActor.markSynced(records)
        }
    }

    func receive(_ records: [PressureHistoryRecord]) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        // A key of its own, as a write: the sync hands over only records under a key this device
        // holds, so opening never makes one for them.
        let changes = changes
        return DeferredTask {
            defer { changes.advance() }
            try await handle.modelActor().receive(records)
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

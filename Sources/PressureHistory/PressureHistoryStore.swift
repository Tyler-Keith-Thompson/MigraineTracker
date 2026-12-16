import Afluent
// PressureReading comes from BarometerService for now; it may move to a model module of its own
// once the forecast service (MT-26) needs it too.
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import os
import SwiftData

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a PressureHistoryError or, once cancelled, CancellationError.
/// Every pressure reading the app has taken, kept on the device and read back by time range.
@Mockable
public protocol PressureHistoryStore: Sendable {
    /// Keeps `readings`, as work that runs when it is executed.
    ///
    /// Every reading is kept, a duplicate of one already kept included.
    ///
    /// - Parameter readings: The readings to keep, in any order; none is a no-op.
    /// - Returns: Work that keeps all the readings or none of them, and throws
    ///   ``PressureHistoryError/cannotOpenStore`` when the store couldn't be opened,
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
    ///   be opened, ``PressureHistoryError/cannotFetch`` when it couldn't be read, or
    ///   `CancellationError` when it was cancelled.
    func readings(in interval: DateInterval) -> any AsynchronousUnitOfWork<[PressureReading]>
}

// SwiftData rather than SQLite (GRDB, or SQLite by hand): the history will sync through the
// CloudKit private database (MT-20), which SwiftData does with a ModelConfiguration and no sync
// code of the app's own. GRDB would need a CloudKit sync layer written and tested here.
struct _PressureHistoryStore: PressureHistoryStore {
    private static let logger = Logger(subsystem: "PressureHistory", category: "_PressureHistoryStore")

    // Opened once, when the factory makes the store; a store that couldn't be opened reports it
    // from every call, since a factory that threw would leave every caller holding a Result. The
    // factory keeps the store it made, so `.failure(.cannotOpenStore)` stays for the life of the
    // process. The case that reaches it is a launch before the first unlock after a restart, while
    // Application Support is still protected; retrying the open belongs with background recording
    // (MT-18), which is what launches the app then.
    private let handle: Result<PressureHistoryModelActorHandle, PressureHistoryError>

    /// A store kept as `configuration` says: in memory, or in a file.
    init(_ configuration: ModelConfiguration) {
        do {
            let container = try ModelContainer(for: StoredPressureReading.self, configurations: configuration)
            handle = .success(PressureHistoryModelActorHandle(container))
        } catch {
            let error = error as NSError
            Self.logger.error("Opening the store failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            handle = .failure(.cannotOpenStore)
        }
    }

    func append(_ readings: [PressureReading]) -> any AsynchronousUnitOfWork<Void> {
        let handle = handle
        return DeferredTask { try await handle.get().modelActor().append(readings) }
    }

    func readings(in interval: DateInterval) -> any AsynchronousUnitOfWork<[PressureReading]> {
        let handle = handle
        return DeferredTask { try await handle.get().modelActor().readings(in: interval) }
    }
}

extension ModelConfiguration {
    // Sync stays off until MT-20 turns on the CloudKit private database; `.automatic` would start
    // it as soon as the app gained an iCloud entitlement.
    /// The history kept in memory, gone when the store is.
    fileprivate static var inMemory: ModelConfiguration {
        ModelConfiguration("PressureHistory", isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    }

    /// The history kept in the file at `url`.
    fileprivate static func file(_ url: URL) -> ModelConfiguration {
        ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
    }
}

extension Container {
    // Cached: the store holds its ModelContainer, and a second one over the same readings would
    // be a second store that the first one's readings never reach.
    /// The pressure history every screen resolves: kept in memory unless the app registers the
    /// file store in its place.
    public static let pressureHistoryStore = Factory(scope: .cached) {
        _PressureHistoryStore(.inMemory) as PressureHistoryStore
    }

    // Cached for each URL: the store holds its ModelContainer, and one per URL is enough; a
    // second would open its own SQLite connection over the same file. The cache is keyed by the
    // URL value, so two spellings of one file's URL get a store each.
    /// The pressure history kept in the file at a URL, which the app registers as
    /// ``pressureHistoryStore``; every resolution with the same URL gets the same store. SwiftData
    /// creates the file, and the directories above it, when they don't exist.
    public static let pressureHistoryFileStore = Factory(scope: .cached) { (url: URL) in
        _PressureHistoryStore(.file(url)) as PressureHistoryStore
    }
}

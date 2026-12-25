import Afluent
import DependencyInjection
import Foundation
import MigraineLog
import Mockable

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a MovementHourStoreError or, once cancelled, CancellationError.
/// The hours of movement the watch sent, each with when it arrived, kept on this device alone for the
/// predictions to learn from.
///
/// Each hour is sealed with AES-256-GCM under the data key the person's records are sealed under,
/// and the file is protected until the device's first unlock and left out of backups. An hour goes
/// once it started more than 400 days ago, a little over the year the predictions learn from: no read
/// gives it from then on, and the next one takes it out of the file.
///
/// Reading a store that holds nothing makes no key; keeping the first hour makes one when none is
/// kept, as the app's own records do, waiting in memory while another of the person's devices may
/// still share theirs.
@Mockable
public protocol MovementHourStore: Sendable {
    /// How many calls to ``keep(_:)`` the store has finished since it was made, failed ones included:
    /// the same count means the same hours, but for those that have since passed their 400 days.
    var revision: Int { get }

    /// Keeps `hours`, as work that runs when it is executed.
    ///
    /// Of two hours with the same start, one kept before included, the one with more seconds
    /// recorded is kept, with when that one arrived, and the earlier kept of a tie. When the key can't be had or the file can't
    /// be written for now, the hours wait in memory, are read back with the rest, and the next call
    /// writes them.
    ///
    /// - Parameter hours: The hours, in any order.
    /// - Returns: Work that writes them, and throws ``MovementHourStoreError/cannotRead`` when the
    ///   file couldn't be read, ``MovementHourStoreError/dataKeyUnavailable`` when the key couldn't
    ///   be had, ``MovementHourStoreError/cannotSave`` when the file couldn't be written, or
    ///   `CancellationError` when it was cancelled.
    func keep(_ hours: [ReceivedMovementHour]) -> any AsynchronousUnitOfWork<Void>

    /// The hours kept that start in `interval`, its end left out, earliest first, as work that runs
    /// when it is executed.
    ///
    /// The ones that have passed their 400 days are left out and taken out of the file; when it can't
    /// be written for now, the read gives the rest all the same, and the next one tries again.
    ///
    /// - Parameter interval: The span the hours start in.
    /// - Returns: Work that yields the hours, and throws ``MovementHourStoreError/cannotRead`` when
    ///   the file couldn't be read, ``MovementHourStoreError/dataKeyUnavailable`` when the keys held
    ///   couldn't be read for now, or `CancellationError` when it was cancelled.
    func hours(in interval: DateInterval) -> any AsynchronousUnitOfWork<[ReceivedMovementHour]>
}

struct _MovementHourStore: MovementHourStore {
    // The app's one clock of dates, which lives beside the log it was first made for.
    @ConstructorInjected(Container.migraineLogClock) private var clock: WallClock
    private let sealed: SealedMovementHours
    private let changes = StoreRevision()

    /// A store kept in `storage`, its hours sealed under the keys `keys` gives; nothing is read until
    /// the first call.
    init(_ storage: MovementHourStorage, keys: some MovementHourKeys) {
        sealed = SealedMovementHours(storage, keys: keys)
    }

    var revision: Int {
        changes.current
    }

    func keep(_ hours: [ReceivedMovementHour]) -> any AsynchronousUnitOfWork<Void> {
        let (sealed, changes, clock) = (sealed, changes, clock)
        return DeferredTask {
            // A keep that failed counts too: its hours wait in memory, where a read finds them.
            defer { changes.advance() }
            try await sealed.keep(hours, now: clock.now)
        }
    }

    // Doesn't count in the revision, though it may take expired hours out: a reader that compares the
    // revision to know whether to read again would otherwise be sent back by its own read, and the
    // expired hours are older than any the predictions ask for.
    func hours(in interval: DateInterval) -> any AsynchronousUnitOfWork<[ReceivedMovementHour]> {
        let (sealed, clock) = (sealed, clock)
        return DeferredTask { try await sealed.hours(in: interval, now: clock.now) }
    }
}

extension Container {
    // Cached: the store in memory holds the hours, and a second one would hold others.
    /// The store the watch's hours arrive in and the predictions read: kept in memory, under a key
    /// made with it, unless the app registers the file store in its place.
    public static let movementHourStore = Factory(scope: .cached) {
        _MovementHourStore(.inMemory, keys: EphemeralKeys()) as MovementHourStore
    }

    // Cached for each URL: two stores over one file could write over each other.
    /// The store kept in the file at a URL, which the app registers as ``movementHourStore``; every
    /// resolution with the same URL gets the same store.
    ///
    /// Its hours are sealed under the data keys ``/EnvelopeEncryption/DataKeyStore`` keeps
    /// (`Container.dataKeyStore`). The file, and the directories above it, are made when they don't
    /// exist, and the file is protected until the device's first unlock and left out of backups.
    public static let movementHourFileStore = Factory(scope: .cached) { (url: URL) in
        _MovementHourStore(.file(url), keys: KeychainKeys()) as MovementHourStore
    }
}

import Afluent
import Foundation
import HealthService
import MigraineLog
import os

// Health holds a copy of the log, written after the log and best effort: each write is a job on
// the shared Health queue (Container.healthWriteQueue) that nothing waits for, so a slow, refused or
// failed write never holds up or changes what a screen says about the log, and like the log's own
// writes it isn't cancelled when the screen goes away. The queue runs one job at a time, in order,
// so Undo's removal can never land before a save of the same migraine. A migraine is written only
// once it is kept, never while Undo could still take it back. The home screen and the history screen
// both write here, so a migraine logged or deleted on either reaches Health the same way.
//
// Each job is given the service, log and clock it uses: it runs in the queue's own task, which
// sees the container current when the queue was made rather than the one the screen was built in.
/// The migraines the screens log and delete, copied into Apple Health.
public enum HealthSync {
    private static let logger = Logger(subsystem: "MigraineLogging", category: "HealthSync")

    // Asked once Undo's time has run out rather than as the migraine is saved: HealthKit's sheet
    // covers the screen, Undo included, for as long as the person reads it.
    /// Writes `entry`, whose Undo time ran out, to Health. When the person hasn't been asked for
    /// access yet, asks first and then writes every migraine in `migraineLog`, those logged while
    /// waiting for the first answer included.
    public nonisolated static func keep(
        _ entry: MigraineEntry,
        migraineLog: MigraineLogStore,
        health: HealthService,
        on queue: SerialTaskQueue
    ) {
        queue.enqueueWithoutWaiting {
            await run(writing: "a migraine") {
                health.needsAuthorization()
                    .flatMap { needsAuthorization in
                        guard needsAuthorization else { return health.save(entry).eraseToAnyUnitOfWork() }
                        return health.requestAuthorization()
                            .flatMap { saveAll(from: migraineLog, to: health, startedBefore: .distantFuture, excluding: nil) }
                            .eraseToAnyUnitOfWork()
                    }
            }
        }
    }

    // A later migraine logged during this one's Undo time takes Undo away from it, so it is kept
    // without its time running out. It never asks: the sheet would cover the new migraine's Undo,
    // and the first migraine whose time does run out asks and writes this one with the rest.
    /// Writes `entry`, kept because another migraine was logged before its Undo time ran out, to
    /// Health, unless the person hasn't been asked for access yet.
    public nonisolated static func save(_ entry: MigraineEntry, to health: HealthService, on queue: SerialTaskQueue) {
        queue.enqueueWithoutWaiting {
            await run(writing: "a migraine") {
                health.needsAuthorization()
                    .flatMap { needsAuthorization in
                        needsAuthorization ? nothing() : health.save(entry).eraseToAnyUnitOfWork()
                    }
            }
        }
    }

    // A migraine logged while Health had no access, one whose Undo time was cut short by the app
    // closing, and one kept while an earlier save failed all reach Health this way, the next time
    // the screen loads. Saving one already there changes nothing: the headache carries the entry's
    // identifier and a version made from what it holds. The cutoff leaves out what is logged after
    // the screen loaded, which reaches Health once it is kept.
    /// Writes to Health every migraine in `migraineLog` that started before `clock`'s time when the
    /// job runs, other than `excluded`, the one Undo can still take back, once the person has let the
    /// app write there.
    public nonisolated static func catchUp(
        excluding excluded: MigraineEntry?,
        migraineLog: MigraineLogStore,
        health: HealthService,
        clock: WallClock,
        on queue: SerialTaskQueue
    ) {
        queue.enqueueWithoutWaiting {
            await run(writing: "the migraines logged") {
                health.needsAuthorization()
                    .flatMap { needsAuthorization in
                        guard !needsAuthorization else { return nothing() }
                        return saveAll(from: migraineLog, to: health, startedBefore: clock.now, excluding: excluded?.id)
                    }
            }
        }
    }

    /// Removes `entry` from Health.
    public nonisolated static func delete(_ entry: MigraineEntry, from health: HealthService, on queue: SerialTaskQueue) {
        queue.enqueueWithoutWaiting {
            await run(writing: "a migraine's removal") {
                health.delete(entry)
            }
        }
    }

    // One save after another: HealthKit takes one sample per sync identifier, so a save it already
    // has is dropped rather than failed, and a failure of one migraine's save leaves the rest to be
    // tried. No access or no Health data ends it, since every save would fail the same way.
    /// The work of writing every migraine in `migraineLog` that started before `cutoff`, other than
    /// `excluded`, to `health`, earliest first.
    nonisolated private static func saveAll(
        from migraineLog: MigraineLogStore,
        to health: HealthService,
        startedBefore cutoff: Date,
        excluding excluded: MigraineEntry.ID?
    ) -> AnyAsynchronousUnitOfWork<Void> {
        migraineLog.entries(in: DateInterval(start: .distantPast, end: cutoff))
            .flatMap { entries in
                DeferredTask {
                    for entry in entries where entry.start < cutoff && entry.id != excluded {
                        do {
                            try await health.save(entry).execute()
                        } catch HealthServiceError.cannotSave {
                            log(HealthServiceError.cannotSave, writing: "a migraine")
                        }
                    }
                }
            }
            .eraseToAnyUnitOfWork()
    }

    /// Work that does nothing, for a branch of a pipeline that writes nothing.
    nonisolated private static func nothing() -> AnyAsynchronousUnitOfWork<Void> {
        DeferredTask {}.eraseToAnyUnitOfWork()
    }

    /// Runs the work `pipeline` makes, logging why Health didn't get `what` when it throws.
    nonisolated private static func run(
        writing what: String,
        _ pipeline: () -> any AsynchronousUnitOfWork<Void>
    ) async {
        do {
            try await pipeline().execute()
        } catch {
            log(error, writing: what)
        }
    }

    /// Logs why Health didn't get a write: at debug when the person said no or the device has no
    /// Health data, which is the app working as asked, and at notice when HealthKit or the log failed.
    nonisolated private static func log(_ error: any Error, writing what: String) {
        switch error {
        case is CancellationError:
            return
        case HealthServiceError.notAuthorized, HealthServiceError.unavailable:
            logger.debug("Health didn't get \(what, privacy: .public): \(String(describing: error), privacy: .public)")
        case let error as HealthServiceError:
            // Payload-free, so it names the failure and carries nothing the person recorded.
            logger.notice("Health didn't get \(what, privacy: .public): \(String(describing: error), privacy: .public)")
        case let error as MigraineLogError:
            // Payload-free too: the log couldn't be read for the migraines to write.
            logger.notice("Health didn't get \(what, privacy: .public): \(String(describing: error), privacy: .public)")
        default:
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            logger.notice("Health didn't get \(what, privacy: .public): \(String(describing: error), privacy: .private)")
        }
    }
}

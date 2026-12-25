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
// once it is kept, never while Undo could still take it back, on whichever screen offers it: the
// record of the migraines not kept (Container.unkeptMigraines) is the app's, not a screen's. The
// home screen and the history screen both write here, so a migraine logged or deleted on either
// reaches Health the same way.
//
// A kept migraine leaves the record when its own job runs rather than when the job is queued, and
// only the job that takes it out writes it. So it is written once however many ways it is handed
// over (Undo's time running out, a later migraine logged, the screen going away), a catch-up that
// runs before its job leaves it to that job, and one removed from the log meanwhile, which a
// removal takes out of the record before it queues the removal from Health, isn't written at all.
//
// Each job is given the service, log, clock and record it uses: it runs in the queue's own task,
// which sees the container current when the queue was made rather than the one the screen was
// built in.
//
// Only migraines and headaches go to Health (PainKind.isHeadache); every other kind is left out
// here, before anything is asked of Health, so keeping joint pain never shows HealthKit's sheet, and
// the service leaves them out again for any other caller.
/// The migraines and headaches the screens log and delete, copied into Apple Health; other kinds of
/// pain stay out of it.
public enum HealthSync {
    private static let logger = Logger(subsystem: "MigraineLogging", category: "HealthSync")
    // RemoteLogging never sends the category "OnDevice", at any level: this names what the person
    // logged and whether they let Health have it.
    private static let onDeviceLogger = Logger(subsystem: "MigraineLogging", category: "OnDevice")

    // Asked once Undo's time has run out rather than as the migraine is saved: HealthKit's sheet
    // covers the screen, Undo included, for as long as the person reads it.
    /// Records `entry`, whose Undo time ran out, as kept in `unkept`, and writes it to Health, once
    /// the job runs and only if `unkept` still holds it then. When the person hasn't been asked for
    /// access yet, asks first and then writes every migraine in `migraineLog`, those logged while
    /// waiting for the first answer included, other than the ones `unkept` holds once the log is read.
    /// An entry of a kind Health doesn't record is taken out of `unkept` and goes no further: it is
    /// neither written nor asked about.
    public nonisolated static func keep(
        _ entry: MigraineEntry,
        migraineLog: MigraineLogStore,
        health: HealthService,
        unkept: UnkeptMigraines,
        on queue: SerialTaskQueue
    ) {
        queue.enqueueWithoutWaiting {
            guard unkept.remove(entry), entry.kind.isHeadache else { return }
            await run(writing: "a migraine") {
                health.needsAuthorization()
                    .flatMap { needsAuthorization in
                        guard needsAuthorization else { return health.save(entry).eraseToAnyUnitOfWork() }
                        return health.requestAuthorization()
                            .flatMap { saveAll(from: migraineLog, to: health, startedBefore: .distantFuture, excluding: unkept) }
                            .eraseToAnyUnitOfWork()
                    }
            }
        }
    }

    // A later migraine logged during this one's Undo time takes Undo away from it, and so does the
    // screen going away, so it is kept without its time running out. It never asks: the sheet would
    // cover the new migraine's Undo, or the screen the person went to, and the first migraine whose
    // time does run out asks and writes this one with the rest.
    /// Records `entry`, kept before its Undo time ran out, as kept in `unkept`, and writes it to
    /// Health, once the job runs and only if `unkept` still holds it then, unless the person hasn't
    /// been asked for access yet or it is of a kind Health doesn't record.
    public nonisolated static func save(
        _ entry: MigraineEntry,
        to health: HealthService,
        unkept: UnkeptMigraines,
        on queue: SerialTaskQueue
    ) {
        queue.enqueueWithoutWaiting {
            guard unkept.remove(entry), entry.kind.isHeadache else { return }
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
    //
    // The migraines not kept yet are read from the record once the log has been read rather than
    // when the job is queued: the job can wait behind a slow write while any screen, not only the one
    // that queued it, logs or adds one, and History adds migraines that started before any cutoff.
    // Every screen records a migraine as not kept before it appends it to the log, and as kept only
    // once Undo can no longer take it back and the job that writes it runs, so every migraine the
    // read holds is kept by the time the record is read, or is in it (its write still to come), or
    // was removed since, whose removal from Health is queued behind this job. Rejected: a cutoff
    // taken when the job is queued, which a backdated start precedes; the log's identifiers read when
    // it is queued, which a read before queuing races the same way; and each screen naming its own
    // migraine, which a catch-up queued by another screen can't see.
    /// Writes to Health every migraine and headache in `migraineLog` that started before `clock`'s
    /// time when the job runs, other than the ones `unkept` holds once the log is read (those Undo
    /// can still take back, on any screen), once the person has let the app write there.
    ///
    /// - Parameters:
    ///   - migraineLog: The log the migraines are read from.
    ///   - health: Apple Health, which they are written to.
    ///   - clock: The clock whose time, when the job runs, the migraines written started before.
    ///   - unkept: The migraines not kept yet, read once the job has read the log.
    ///   - queue: The shared queue every write to Health runs on, in order.
    public nonisolated static func catchUp(
        migraineLog: MigraineLogStore,
        health: HealthService,
        clock: WallClock,
        unkept: UnkeptMigraines,
        on queue: SerialTaskQueue
    ) {
        queue.enqueueWithoutWaiting {
            await run(writing: "the migraines logged") {
                health.needsAuthorization()
                    .flatMap { needsAuthorization in
                        guard !needsAuthorization else { return nothing() }
                        return saveAll(from: migraineLog, to: health, startedBefore: clock.now, excluding: unkept)
                    }
            }
        }
    }

    /// Removes `entry` from Health, unless it is of a kind Health doesn't record, which never went
    /// there.
    public nonisolated static func delete(_ entry: MigraineEntry, from health: HealthService, on queue: SerialTaskQueue) {
        guard entry.kind.isHeadache else { return }
        queue.enqueueWithoutWaiting {
            await run(writing: "a migraine's removal") {
                health.delete(entry)
            }
        }
    }

    // One save after another: HealthKit takes one sample per sync identifier, so a save it already
    // has is dropped rather than failed, and a failure of one migraine's save leaves the rest to be
    // tried. No access or no Health data ends it, since every save would fail the same way.
    /// The work of writing every migraine and headache in `migraineLog` that started before `cutoff`,
    /// other than the ones `unkept` holds once the log is read, to `health`, earliest first.
    nonisolated private static func saveAll(
        from migraineLog: MigraineLogStore,
        to health: HealthService,
        startedBefore cutoff: Date,
        excluding unkept: UnkeptMigraines
    ) -> AnyAsynchronousUnitOfWork<Void> {
        migraineLog.entries(in: DateInterval(start: .distantPast, end: cutoff))
            .flatMap { entries in
                DeferredTask {
                    for entry in entries where entry.kind.isHeadache && entry.start < cutoff && !unkept.contains(entry.id) {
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
            onDeviceLogger.debug("HealthSync: Health didn't get \(what, privacy: .public): \(String(describing: error), privacy: .public)")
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

    // Last in the type, so the planted bugs that count occurrences in this file keep theirs. One
    // job, the removal then the save, so nothing on the queue can land between them. Removed
    // first, as HealthKit drops a save of a sync identifier it already holds at the same version,
    // which a change of start or kind leaves as it was. While `unkept` holds the entry, whatever holds
    // it (Undo, or a kept write still to run) writes it; the screen that changed it gives that holder
    // the changed copy. It never asks for access, as `save` doesn't: the next catch-up writes it once
    // the person has said yes.
    /// Puts `changed` in Health in place of `original`, the same migraine kept with another start or
    /// kind, once the job runs: `original` is removed when it is a migraine or a headache, and `changed`
    /// written when it is one, unless `unkept` holds it then or the person hasn't been asked for
    /// access yet.
    ///
    /// - Parameters:
    ///   - original: The migraine as Health may hold it.
    ///   - changed: The same migraine, its identifier included, as the log now holds it.
    ///   - health: Apple Health.
    ///   - unkept: The migraines not kept yet, read when the job runs.
    ///   - queue: The shared queue every write to Health runs on, in order.
    public nonisolated static func replace(
        _ original: MigraineEntry,
        with changed: MigraineEntry,
        health: HealthService,
        unkept: UnkeptMigraines,
        on queue: SerialTaskQueue
    ) {
        queue.enqueueWithoutWaiting {
            if original.kind.isHeadache {
                await run(writing: "a migraine's removal") {
                    health.delete(original)
                }
            }
            guard changed.kind.isHeadache, !unkept.contains(changed.id) else { return }
            await run(writing: "a migraine") {
                health.needsAuthorization()
                    .flatMap { needsAuthorization in
                        needsAuthorization ? nothing() : health.save(changed).eraseToAnyUnitOfWork()
                    }
            }
        }
    }
}

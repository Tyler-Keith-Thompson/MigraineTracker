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
// A removal is remembered across launches (Container.pendingHealthRemovals) from the moment it is asked
// for, before its job is queued, until it is made, and tried again at each catch-up: nothing else would
// take out of Health a migraine the log no longer holds, whether the removal failed or the app ended
// first. A catch-up queued ahead of the removal's own job makes it early, which leaves that job nothing
// to remove, or a copy just written that it removes and writes again. The log has changed before the
// removal is asked for, so the catch-up never writes back what it removed. Until the removal is made,
// the same migraine is written nowhere: HealthKit drops a save of a sync identifier it already holds at
// the same version, so the old copy would stay and look replaced. So one still waiting never has a newer
// copy a removal could take, and each write makes the removal its migraine waits for first.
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
    /// Records `entry`, whose Undo time ran out, as kept in `records`, and writes it to Health, once
    /// the job runs and only if `records` still holds it then. When the person hasn't been asked for
    /// access yet, asks first, then tries each removal `records` holds and writes every migraine in
    /// `migraineLog`, those logged while waiting for the first answer included, other than the ones not
    /// kept once the log is read.
    /// An entry of a kind Health doesn't record is taken out of the record and goes no further: it is
    /// neither written nor asked about.
    public nonisolated static func keep(
        _ entry: MigraineEntry,
        migraineLog: MigraineLogStore,
        health: HealthService,
        records: HealthSyncRecords,
        on queue: SerialTaskQueue
    ) {
        queue.enqueueWithoutWaiting {
            guard records.unkept.remove(entry), entry.kind.isHeadache else { return }
            await run("A write to Health") {
                health.needsAuthorization()
                    .flatMap { needsAuthorization in
                        guard needsAuthorization else { return write(entry, to: health, removals: records.removals) }
                        return health.requestAuthorization()
                            // A removal recorded before the first answer, by a job the app's end cut short.
                            .flatMap { removeWaiting(records.removals, from: health) }
                            .flatMap { saveAll(from: migraineLog, to: health, startedBefore: .distantFuture, excluding: records) }
                            .eraseToAnyUnitOfWork()
                    }
            }
        }
    }

    // A later migraine logged during this one's Undo time takes Undo away from it, and so does the
    // screen going away, so it is kept without its time running out. It never asks: the sheet would
    // cover the new migraine's Undo, or the screen the person went to, and the first migraine whose
    // time does run out asks and writes this one with the rest.
    /// Records `entry`, kept before its Undo time ran out, as kept in `records`, and writes it to
    /// Health, once the job runs and only if `records` still holds it then, unless the person hasn't
    /// been asked for access yet or it is of a kind Health doesn't record.
    public nonisolated static func save(
        _ entry: MigraineEntry,
        to health: HealthService,
        records: HealthSyncRecords,
        on queue: SerialTaskQueue
    ) {
        queue.enqueueWithoutWaiting {
            guard records.unkept.remove(entry), entry.kind.isHeadache else { return }
            await run("A write to Health") {
                health.needsAuthorization()
                    .flatMap { needsAuthorization in
                        needsAuthorization ? nothing() : write(entry, to: health, removals: records.removals)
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
    /// Tries again each removal `records` holds, then writes to Health every migraine and headache in
    /// `migraineLog` that started before `clock`'s time when the job runs, other than the ones it
    /// holds as not kept once the log is read (those Undo can still take back, on any screen) and the ones whose
    /// removal still has to be made, once the person has let the app write there.
    ///
    /// - Parameters:
    ///   - migraineLog: The log the migraines are read from.
    ///   - health: Apple Health, which they are written to.
    ///   - clock: The clock whose time, when the job runs, the migraines written started before.
    ///   - records: The migraines not kept yet, and those whose copy in Health still has to be removed.
    ///   - queue: The shared queue every write to Health runs on, in order.
    public nonisolated static func catchUp(
        migraineLog: MigraineLogStore,
        health: HealthService,
        clock: WallClock,
        records: HealthSyncRecords,
        on queue: SerialTaskQueue
    ) {
        queue.enqueueWithoutWaiting {
            await run("A catch-up with Health") {
                health.needsAuthorization()
                    .flatMap { needsAuthorization in
                        guard !needsAuthorization else { return nothing() }
                        return removeWaiting(records.removals, from: health)
                            .flatMap { saveAll(from: migraineLog, to: health, startedBefore: clock.now, excluding: records) }
                            .eraseToAnyUnitOfWork()
                    }
            }
        }
    }

    // Recorded here rather than by the job, which the app's end can cut short, or keep from starting.
    /// Removes `entry` from Health, unless it is of a kind Health doesn't record, which never went
    /// there. The removal is in `removals` from now until it is made, so one that fails, or that the
    /// app's end cuts short, is tried again by the next catch-up.
    public nonisolated static func delete(
        _ entry: MigraineEntry,
        from health: HealthService,
        removals: PendingHealthRemovals,
        on queue: SerialTaskQueue
    ) {
        guard entry.kind.isHeadache else { return }
        removals.insert(entry.id)
        queue.enqueueWithoutWaiting {
            await run("A removal from Health") {
                remove(entry, from: health, removals: removals)
            }
        }
    }

    // Recorded again as it starts, as an earlier write of the same migraine may have made the removal
    // and forgotten it before it saved another copy. A refusal stays recorded, as access the person
    // turned off can be turned on again with the old copy still there. Forgotten when nothing was ever
    // written: a device with no Health data never took a copy, nor did Health before the person was
    // first asked, which it refuses the same way as when they said no.
    /// The work of removing `entry` from `health`: it is in `removals` from the start of the work until
    /// it is removed, or until Health turns out never to have held it.
    nonisolated private static func remove(
        _ entry: MigraineEntry,
        from health: HealthService,
        removals: PendingHealthRemovals
    ) -> AnyAsynchronousUnitOfWork<Void> {
        DeferredTask {
            removals.insert(entry.id)
            do {
                try await health.delete(entry).execute()
            } catch HealthServiceError.unavailable {
                removals.remove(entry.id)
                throw HealthServiceError.unavailable
            } catch HealthServiceError.notAuthorized {
                if (try? await health.needsAuthorization().execute()) == true {
                    removals.remove(entry.id)
                }
                throw HealthServiceError.notAuthorized
            }
            removals.remove(entry.id)
        }
        .eraseToAnyUnitOfWork()
    }

    // The old copy first, when it still has to go (see the top of the file); while it can't, the
    // write fails with the removal, and a catch-up makes both.
    /// The work of writing `entry` to `health`, after the removal `removals` holds for it.
    nonisolated private static func write(
        _ entry: MigraineEntry,
        to health: HealthService,
        removals: PendingHealthRemovals
    ) -> AnyAsynchronousUnitOfWork<Void> {
        guard removals.identifiers.contains(entry.id) else { return health.save(entry).eraseToAnyUnitOfWork() }
        return remove(entry, from: health, removals: removals)
            .flatMap { health.save(entry).eraseToAnyUnitOfWork() }
            .eraseToAnyUnitOfWork()
    }

    // Any migraine of the identifier serves: the service removes a headache by its identifier alone,
    // which is all that is remembered. A failure of one leaves the rest to be tried, but no access ends
    // it, since every removal would fail the same way. For a person who refused, the list then only
    // grows, which is acceptable: an identifier for each migraine they delete or change, a few dozen
    // bytes, of which one is tried at each catch-up. Dropping them would leave Health the old copies
    // of a person who allowed it, turned it off and turns it on again, which Health tells the app no
    // differently from a first refusal.
    /// The work of trying again each removal `removals` holds, which throws
    /// ``HealthServiceError/notAuthorized`` at the first refused for want of access.
    nonisolated private static func removeWaiting(
        _ removals: PendingHealthRemovals,
        from health: HealthService
    ) -> AnyAsynchronousUnitOfWork<Void> {
        DeferredTask {
            for identifier in removals.identifiers {
                do {
                    try await remove(MigraineEntry(id: identifier, start: .distantPast), from: health, removals: removals).execute()
                } catch HealthServiceError.notAuthorized {
                    throw HealthServiceError.notAuthorized
                } catch {
                    log(error, from: "A removal from Health")
                }
            }
        }
        .eraseToAnyUnitOfWork()
    }

    // One save after another: HealthKit takes one sample per sync identifier, so a save it already
    // has is dropped rather than failed, and a failure of one migraine's save leaves the rest to be
    // tried. No access or no Health data ends it, since every save would fail the same way.
    /// The work of writing every migraine and headache in `migraineLog` that started before `cutoff`,
    /// other than the ones `records` holds once the log is read, to
    /// `health`, earliest first.
    nonisolated private static func saveAll(
        from migraineLog: MigraineLogStore,
        to health: HealthService,
        startedBefore cutoff: Date,
        excluding records: HealthSyncRecords
    ) -> AnyAsynchronousUnitOfWork<Void> {
        migraineLog.entries(in: DateInterval(start: .distantPast, end: cutoff))
            .flatMap { entries in
                DeferredTask {
                    let waiting = records.removals.identifiers
                    let kept = entries.filter { !waiting.contains($0.id) }
                    for entry in kept where entry.kind.isHeadache && entry.start < cutoff && !records.unkept.contains(entry.id) {
                        do {
                            try await health.save(entry).execute()
                        } catch HealthServiceError.cannotSave {
                            log(HealthServiceError.cannotSave, from: "A write to Health")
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

    /// Runs the work `pipeline` makes, logging why `what` failed when it throws.
    nonisolated private static func run(
        _ what: String,
        _ pipeline: () -> any AsynchronousUnitOfWork<Void>
    ) async {
        do {
            try await pipeline().execute()
        } catch {
            log(error, from: what)
        }
    }

    // `what` names the work and never what it was about: any of these lines but the first may be sent.
    /// Logs why `what`, a write or a removal, failed: at debug when the person said no or the device has no
    /// Health data, which is the app working as asked, and at notice when HealthKit or the log failed.
    nonisolated private static func log(_ error: any Error, from what: String) {
        switch error {
        case is CancellationError:
            return
        case HealthServiceError.notAuthorized, HealthServiceError.unavailable:
            onDeviceLogger.debug("HealthSync: \(what, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        case let error as HealthServiceError:
            // Payload-free, so it names the failure and carries nothing the person recorded.
            logger.notice("\(what, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        case let error as MigraineLogError:
            // Payload-free too: the log couldn't be read for the migraines to write.
            logger.notice("\(what, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        default:
            // Nothing else is thrown, but an error of unknown shape could carry a value.
            logger.notice("\(what, privacy: .public) failed: \(String(describing: error), privacy: .private)")
        }
    }

    // Last in the type, so the planted bugs that count occurrences in this file keep theirs. One
    // job, the removal then the save, so nothing on the queue can land between them. Removed
    // first, as HealthKit drops a save of a sync identifier it already holds at the same version,
    // which a change of start or kind leaves as it was; so when the removal fails, the save waits with
    // it for a catch-up. While `unkept` holds the entry, whatever holds
    // it (Undo, or a kept write still to run) writes it; the screen that changed it gives that holder
    // the changed copy. It never asks for access, as `save` doesn't: the next catch-up writes it once
    // the person has said yes.
    /// Puts `changed` in Health in place of `original`, the same migraine kept with another start or
    /// kind, once the job runs: `original` is removed when it is a migraine or a headache, and `changed`
    /// written when it is one, unless `records` holds it as not kept then or the person hasn't been asked for
    /// access yet. The removal is in `records` from now until it is made; when it fails, `changed` is
    /// written by the catch-up that makes it.
    ///
    /// - Parameters:
    ///   - original: The migraine as Health may hold it.
    ///   - changed: The same migraine, its identifier included, as the log now holds it.
    ///   - health: Apple Health.
    ///   - records: The migraines not kept yet, and those whose copy in Health still has to be removed.
    ///   - queue: The shared queue every write to Health runs on, in order.
    public nonisolated static func replace(
        _ original: MigraineEntry,
        with changed: MigraineEntry,
        health: HealthService,
        records: HealthSyncRecords,
        on queue: SerialTaskQueue
    ) {
        // Before the job, as `delete` records it.
        if original.kind.isHeadache {
            records.removals.insert(original.id)
        }
        queue.enqueueWithoutWaiting {
            if original.kind.isHeadache {
                await run("A removal from Health") {
                    remove(original, from: health, removals: records.removals)
                }
            }
            guard changed.kind.isHeadache, !records.unkept.contains(changed.id), !records.removals.identifiers.contains(changed.id) else { return }
            await run("A write to Health") {
                health.needsAuthorization()
                    .flatMap { needsAuthorization in
                        needsAuthorization ? nothing() : health.save(changed).eraseToAnyUnitOfWork()
                    }
            }
        }
    }
}

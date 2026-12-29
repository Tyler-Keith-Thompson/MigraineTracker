import Afluent
import Clocks
import Foundation
import HealthService
import MigraineLog
import os

/// Where logging pain stands, on a screen that logs it with Undo for ten seconds after: a case for
/// each thing its buttons and the words about the entry can show, each after a tap holding the entry
/// the words are about, so they can name its kind.
///
/// A screen holds one in its state, starts the work each case waits on with
/// ``outcome(log:health:records:queue:undoClock:)`` each time it changes, and moves on to what that
/// work ends in through ``compareExchange(expected:desired:)``, so work that ends after a tap moved
/// the screen on changes nothing; an end it doesn't show, it hands to
/// ``abandon(health:records:lost:queue:)``. When the screen goes away, ``leave(health:records:queue:)``
/// keeps the migraine it was offering Undo for and says what the screen shows if it comes back.
///
/// ```swift
/// .task(id: logState) {
///     let started = logState
///     let outcome = await started.outcome(
///         log: log, health: health, records: records, queue: queue, undoClock: clock
///     )
///     guard let result = outcome else { return }
///     guard !Task.isCancelled, logState.compareExchange(expected: started, desired: result) else {
///         result.abandon(health: health, records: records, lost: lost, queue: queue)
///         return
///     }
/// }
/// .onDisappear { logState = logState.leave(health: health, records: records, queue: queue) }
/// ```
public enum MigraineLogState: Hashable, Sendable {
    private static let logger = Logger(subsystem: "MigraineLogging", category: "MigraineLogState")

    /// Nothing logged since the screen appeared; the button is on.
    case ready
    /// The entry is being saved; the button is off, so a second tap logs nothing.
    case saving(MigraineEntry)
    /// The entry was saved; the screen says when the migraine started and offers Undo until its
    /// time runs out.
    case logged(MigraineEntry)
    /// The entry was saved and Undo's time ran out; the screen still says when it started.
    case kept(MigraineEntry)
    /// Undo was tapped and the entry is being removed; both buttons are off.
    case removing(MigraineEntry)
    /// The entry was removed; the screen says so.
    case removed(MigraineEntry)
    /// The entry couldn't be removed; the screen says so, and where to delete it instead.
    case notRemoved(MigraineEntry)
    /// The entry couldn't be saved; the screen says so, and the button is on to try again.
    case failed(MigraineEntry)

    /// Whether this state follows a tap that changed the log: a migraine logged, or one removed.
    public var changesTheLog: Bool {
        switch self {
        case .logged, .removed: true
        case .ready, .saving, .kept, .removing, .notRemoved, .failed: false
        }
    }

    /// Whether an entry is being saved or removed, which turns the buttons off.
    public var isBusy: Bool {
        switch self {
        case .saving, .removing: true
        case .ready, .logged, .kept, .removed, .notRemoved, .failed: false
        }
    }

    /// The entry Undo would remove while it shows, or nil when it doesn't.
    public var undoable: MigraineEntry? {
        switch self {
        case .logged(let entry), .removing(let entry): entry
        case .ready, .saving, .kept, .removed, .notRemoved, .failed: nil
        }
    }

    /// The entry that isn't kept yet: being saved, or one Undo can still take back. Health doesn't
    /// get it until it is.
    public var unkept: MigraineEntry? {
        switch self {
        case .saving(let entry), .logged(let entry), .removing(let entry): entry
        case .ready, .kept, .removed, .notRemoved, .failed: nil
        }
    }

    /// Whether this is what a save or a removal ended in, which the screen brings into sight and
    /// VoiceOver says.
    public var answersATap: Bool {
        switch self {
        case .logged, .removed, .notRemoved, .failed: true
        case .ready, .saving, .kept, .removing: false
        }
    }

    // Named for the atomic operation it mirrors: work a state started ends after a tap may have
    // moved the screen on, and only the state the work was started for may give way to its outcome.
    /// Replaces this state with `desired` if it is still `expected`, and leaves it as it is otherwise.
    ///
    /// - Parameters:
    ///   - expected: The state the work that ended was started for.
    ///   - desired: The state the work ended in.
    /// - Returns: Whether the state was replaced.
    @discardableResult
    public mutating func compareExchange(expected: MigraineLogState, desired: MigraineLogState) -> Bool {
        guard self == expected else { return false }
        self = desired
        return true
    }

    /// How long Undo shows after a migraine is logged.
    public static let undoTime = Duration.seconds(10)

    // One place for what every screen that logs a migraine waits on, so the home screen's button and
    // the history screen's added migraine save, time Undo, remove and copy to Health the same way.
    // The screen keeps what is its own: the words, and what else changes with the log.
    /// Does the work this state waits on and says what it ends in: the save or the removal a tap
    /// started, or Undo's time on `undoClock`; for ``kept(_:)``, copies the entry to Health with
    /// ``HealthSync/keep(_:migraineLog:health:records:on:)``.
    ///
    /// The entry is in `unkept` from before its save starts until its copy to Health runs, or it is
    /// removed or not saved; a removal that fails leaves it in the log, kept, and copies it to Health.
    /// The save and the removal run in tasks of their own, so they finish when the caller is cancelled
    /// meanwhile. A caller that doesn't show what the work ended in, cancelled or moved on, hands it
    /// to ``abandon(health:records:lost:queue:)``, which keeps a migraine saved with no Undo
    /// shown for it and records a save or a removal that failed.
    ///
    /// - Parameters:
    ///   - log: The migraine log a save or a removal writes to.
    ///   - health: Apple Health, which a removal and a kept entry are copied to.
    ///   - records: The migraines not kept yet, and those whose copy in Health still has to be removed.
    ///   - queue: The shared queue every write to Health runs on, in order.
    ///   - undoClock: The clock Undo's time is kept by.
    /// - Returns: ``logged(_:)`` or ``failed(_:)`` after ``saving(_:)``, ``kept(_:)`` once Undo's time
    ///   runs out after ``logged(_:)``, ``removed(_:)`` or ``notRemoved(_:)`` after ``removing(_:)``, and
    ///   `nil` for every other state, or when Undo's wait is cancelled.
    public func outcome(
        log: MigraineLogStore,
        health: HealthService,
        records: HealthSyncRecords,
        queue: SerialTaskQueue,
        undoClock: AnyClock<Duration>
    ) async -> MigraineLogState? {
        switch self {
        case .saving(let entry):
            // Awaiting a task's value doesn't cancel it: when the screen goes away meanwhile, this
            // waits for the save to finish, and the screen, showing nothing, abandons what it ended
            // in, which keeps the migraine (`abandon`).
            return await Self.append(entry, to: log, unkept: records.unkept).value
        case .logged(let entry):
            do {
                try await undoClock.sleep(for: Self.undoTime)
            } catch {
                // Cancelled: Undo was tapped, another migraine was logged, or the screen went away.
                return nil
            }
            return .kept(entry)
        case .removing(let entry):
            return await Self.remove(entry, from: log, health: health, records: records, queue: queue).value
        case .kept(let entry):
            HealthSync.keep(entry, migraineLog: log, health: health, records: records, on: queue)
            return nil
        case .ready, .removed, .notRemoved, .failed:
            return nil
        }
    }

    // The write runs in a task of its own rather than in the screen's: going to another screen
    // mid-save cancels the screen's task, which would cancel the write and drop the migraine the
    // person tapped for without a word. Only the words that follow belong to the screen, so a screen
    // that went away skips them. Rejected: Afluent's `run()`, which hands back no result to say
    // whether it saved.
    // Recorded as not kept before the task starts, so no read of the log can hold the entry while
    // the record doesn't.
    /// The work of keeping `entry` in `log`, started now and not cancelled with the screen, ending in
    /// the state the screen shows after it. `entry` is in `unkept` from now until it is kept, so
    /// Health gets it only once Undo can no longer take it back (``HealthSync``); a save that fails
    /// takes it out again.
    nonisolated static func append(
        _ entry: MigraineEntry,
        to log: MigraineLogStore,
        unkept: UnkeptMigraines
    ) -> Task<MigraineLogState, Never> {
        unkept.insert(entry)
        return Task {
            do {
                try await log.append(entry).execute()
                return .logged(entry)
            } catch let error as MigraineLogError {
                // Payload-free, so it names the failure and carries nothing the person recorded.
                logger.error("Saving an entry failed: \(String(describing: error), privacy: .public)")
                unkept.remove(entry)
                return .failed(entry)
            } catch {
                // The store throws nothing else, but an error of unknown shape could carry a value.
                logger.error("Saving an entry failed: \(String(describing: error), privacy: .private)")
                unkept.remove(entry)
                return .failed(entry)
            }
        }
    }

    // In a task of its own for the reason `append` gives: leaving the screen must not cancel a
    // removal the person tapped for. An entry the log no longer holds is what Undo asked for, so it
    // counts as removed.
    // Left in the record until the log no longer holds it, so no catch-up copies to Health a
    // migraine the person took back while its removal runs. One the log couldn't remove is kept:
    // Undo is gone, and the screen says to delete it in History; so it is copied to Health now, by
    // the job that takes it out of the record, rather than left for a catch-up a screen away.
    /// The work of removing `entry` from `log`, started now and not cancelled with the screen, ending
    /// in the state the screen shows after it. Once removed, the entry is taken out of `unkept` and
    /// removed from Health too, on `queue` after any write to Health asked for before it, which the
    /// state doesn't wait for (``HealthSync``). One the log couldn't remove stays in the log, kept,
    /// and is copied to Health with ``HealthSync/save(_:to:records:on:)``.
    nonisolated static func remove(
        _ entry: MigraineEntry,
        from log: MigraineLogStore,
        health: HealthService,
        records: HealthSyncRecords,
        queue: SerialTaskQueue
    ) -> Task<MigraineLogState, Never> {
        Task {
            do {
                try await log.remove(entry).execute()
                records.unkept.remove(entry)
                HealthSync.delete(entry, from: health, removals: records.removals, on: queue)
                return .removed(entry)
            } catch MigraineLogError.entryNotFound {
                logger.notice("The entry to undo was no longer in the log")
                records.unkept.remove(entry)
                HealthSync.delete(entry, from: health, removals: records.removals, on: queue)
                return .removed(entry)
            } catch let error as MigraineLogError {
                // Payload-free, so it names the failure and carries nothing the person recorded.
                logger.error("Removing an entry failed: \(String(describing: error), privacy: .public)")
                HealthSync.save(entry, to: health, records: records, on: queue)
                return .notRemoved(entry)
            } catch {
                // The store throws nothing else, but an error of unknown shape could carry a value.
                logger.error("Removing an entry failed: \(String(describing: error), privacy: .private)")
                HealthSync.save(entry, to: health, records: records, on: queue)
                return .notRemoved(entry)
            }
        }
    }

    // Once the screen is gone nothing can offer Undo for the migraine, so it is kept and copied to
    // Health now rather than at the next catch-up, which may be a screen away. Saved without asking:
    // HealthKit's sheet would cover whatever screen the person went to; a person not yet asked gets
    // it with the rest once the first migraine whose Undo runs out asks. A save or a removal still
    // running is left to its own task, whose end the screen abandons; the removal takes its migraine
    // out of the record once the log no longer holds it. The screen comes back ready, so it offers no
    // Undo for a migraine already kept, and says nothing of a removal under way: showing it still would
    // start it a second time, and one that failed would be told by the screen and by the app's card.
    /// Keeps the migraine this state offers Undo for, or keeps as kept, for a screen that goes away
    /// in it, copying it to Health with ``HealthSync/save(_:to:records:on:)``, and returns the state
    /// the screen shows if it comes back.
    ///
    /// - Parameters:
    ///   - health: Apple Health, which the migraine is copied to.
    ///   - records: The migraines not kept yet, and those whose copy in Health still has to be removed.
    ///   - queue: The shared queue every write to Health runs on, in order.
    /// - Returns: ``ready``, whatever this state was.
    public func leave(
        health: HealthService,
        records: HealthSyncRecords,
        queue: SerialTaskQueue
    ) -> MigraineLogState {
        switch self {
        case .logged(let entry), .kept(let entry):
            HealthSync.save(entry, to: health, records: records, on: queue)
            return .ready
        case .ready, .saving, .removing, .removed, .notRemoved, .failed:
            return .ready
        }
    }

    // Only a save's end holds a migraine no one else will keep: when Undo's time running out isn't
    // shown, the screen leaving or a later migraine has already kept it, or Undo is taking it back, so
    // copying it here could write one the person undid; a removal that failed has already copied its
    // migraine (`remove`). A migraine deleted meanwhile is out of the record by the time its copy runs,
    // so it isn't written.
    // A save or a removal that failed is told nowhere else once the screen is gone, and the person
    // believes the migraine they tapped for is logged, or the one they took back is gone. One that
    // worked is what they believe already, so nothing is said of it; it is counted, as the screen that
    // shows the log now may have read it before.
    /// Takes over what a save or a removal ended in when the screen doesn't show this end: a migraine
    /// saved is kept, as no Undo is offered for it, and copied to Health with
    /// ``HealthSync/save(_:to:records:on:)``; one that wasn't saved, or wasn't removed, goes in `lost`,
    /// which the app shows over whichever screen the person went to, and what `lost` holds of one removed
    /// is dropped. One that worked is counted in ``LostMigraines/changeCount``. Does nothing for every
    /// other state.
    ///
    /// - Parameters:
    ///   - health: Apple Health, which the migraine is copied to.
    ///   - records: The migraines not kept yet, and those whose copy in Health still has to be removed.
    ///   - lost: The app's record of the entries whose save, removal or edit failed with no screen showing it.
    ///   - queue: The shared queue every write to Health runs on, in order.
    public func abandon(
        health: HealthService,
        records: HealthSyncRecords,
        lost: LostMigraines,
        queue: SerialTaskQueue
    ) {
        switch self {
        case .logged(let entry):
            HealthSync.save(entry, to: health, records: records, on: queue)
            lost.logChanged()
        case .removed(let entry):
            lost.removed(entry)
            lost.logChanged()
        case .failed(let entry):
            lost.insert(entry, change: .save)
        case .notRemoved(let entry):
            lost.insert(entry, change: .removal)
        case .ready, .saving, .kept, .removing:
            break
        }
    }
}

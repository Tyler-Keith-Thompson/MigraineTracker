import Afluent
import Clocks
import HealthService
import MigraineLog
import os

/// Where logging a migraine stands, on a screen that logs one with Undo for ten seconds after: a
/// case for each thing its buttons and the words about the migraine can show.
///
/// A screen holds one in its state, starts the work each case waits on with ``outcome(log:health:queue:undoClock:)``
/// each time it changes, and moves on to what that work ends in through
/// ``compareExchange(expected:desired:)``, so work that ends after a tap moved the screen on
/// changes nothing.
///
/// ```swift
/// .task(id: logState) {
///     let started = logState
///     guard let result = await started.outcome(log: log, health: health, queue: queue, undoClock: clock) else { return }
///     guard !Task.isCancelled else { return }
///     logState.compareExchange(expected: started, desired: result)
/// }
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
    case removed
    /// The entry couldn't be removed; the screen says so, and where to delete it instead.
    case notRemoved
    /// The entry couldn't be saved; the screen says so, and the button is on to try again.
    case failed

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
    /// ``HealthSync/keep(_:migraineLog:health:on:)``.
    ///
    /// The save and the removal run in tasks of their own, so they finish when the caller is
    /// cancelled meanwhile; the caller then writes nothing.
    ///
    /// - Parameters:
    ///   - log: The migraine log a save or a removal writes to.
    ///   - health: Apple Health, which a removal and a kept entry are copied to.
    ///   - queue: The shared queue every write to Health runs on, in order.
    ///   - undoClock: The clock Undo's time is kept by.
    /// - Returns: ``logged(_:)`` or ``failed`` after ``saving(_:)``, ``kept(_:)`` once Undo's time
    ///   runs out after ``logged(_:)``, ``removed`` or ``notRemoved`` after ``removing(_:)``, and
    ///   `nil` for every other state, or when Undo's wait is cancelled.
    public func outcome(
        log: MigraineLogStore,
        health: HealthService,
        queue: SerialTaskQueue,
        undoClock: AnyClock<Duration>
    ) async -> MigraineLogState? {
        switch self {
        case .saving(let entry):
            // Awaiting a task's value doesn't cancel it: when the screen goes away meanwhile, this
            // waits for the save to finish, and the screen then writes nothing.
            return await Self.append(entry, to: log).value
        case .logged(let entry):
            do {
                try await undoClock.sleep(for: Self.undoTime)
            } catch {
                // Cancelled: Undo was tapped, another migraine was logged, or the screen went away.
                return nil
            }
            return .kept(entry)
        case .removing(let entry):
            return await Self.remove(entry, from: log, health: health, queue: queue).value
        case .kept(let entry):
            HealthSync.keep(entry, migraineLog: log, health: health, on: queue)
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
    /// The work of keeping `entry` in `log`, started now and not cancelled with the screen, ending in
    /// the state the screen shows after it. Health gets the entry only once Undo can no longer take
    /// it back (``HealthSync``).
    nonisolated static func append(_ entry: MigraineEntry, to log: MigraineLogStore) -> Task<MigraineLogState, Never> {
        Task {
            do {
                try await log.append(entry).execute()
                return .logged(entry)
            } catch let error as MigraineLogError {
                // Payload-free, so it names the failure and carries nothing the person recorded.
                logger.error("Logging a migraine failed: \(String(describing: error), privacy: .public)")
                return .failed
            } catch {
                // The store throws nothing else, but an error of unknown shape could carry a value.
                logger.error("Logging a migraine failed: \(String(describing: error), privacy: .private)")
                return .failed
            }
        }
    }

    // In a task of its own for the reason `append` gives: leaving the screen must not cancel a
    // removal the person tapped for. An entry the log no longer holds is what Undo asked for, so it
    // counts as removed.
    /// The work of removing `entry` from `log`, started now and not cancelled with the screen, ending
    /// in the state the screen shows after it. Once removed, the entry is removed from Health too, on
    /// `queue` after any write to Health asked for before it, which the state doesn't wait for
    /// (``HealthSync``).
    nonisolated static func remove(
        _ entry: MigraineEntry,
        from log: MigraineLogStore,
        health: HealthService,
        queue: SerialTaskQueue
    ) -> Task<MigraineLogState, Never> {
        Task {
            do {
                try await log.remove(entry).execute()
                HealthSync.delete(entry, from: health, on: queue)
                return .removed
            } catch MigraineLogError.entryNotFound {
                logger.notice("The migraine to undo was no longer in the log")
                HealthSync.delete(entry, from: health, on: queue)
                return .removed
            } catch let error as MigraineLogError {
                // Payload-free, so it names the failure and carries nothing the person recorded.
                logger.error("Removing a migraine failed: \(String(describing: error), privacy: .public)")
                return .notRemoved
            } catch {
                // The store throws nothing else, but an error of unknown shape could carry a value.
                logger.error("Removing a migraine failed: \(String(describing: error), privacy: .private)")
                return .notRemoved
            }
        }
    }
}

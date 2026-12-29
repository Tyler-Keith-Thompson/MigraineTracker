import Afluent
import Foundation
import MigraineLog
import os

// Apart from MigraineLogState: the triggers change over an entry already kept, while its Undo shows
// and after, and a change of them must not restart the wait Undo's state is keyed by. Each case holds
// the entry as the log keeps it, so the triggers it holds are the ones saved.
/// Where the triggers of one entry stand on a screen that offers them as toggles: saved, being
/// saved, just changed, or not saved the last time, each with the entry as the log keeps it.
///
/// A screen holds one per entry it offers the triggers of, asks for a change with
/// ``choosing(_:)``, and, each time it changes, starts the save it waits on with
/// ``outcome(log:)`` and moves on to its end through ``compareExchange(expected:desired:)``, as it
/// does with a ``MigraineLogState``; an end it doesn't show, it hands to
/// ``LostMigraines/abandon(_:to:isMade:)``.
///
/// ```swift
/// .task(id: selection) {
///     let started = selection
///     guard let result = await started.outcome(log: log) else { return }
///     guard !Task.isCancelled, selection.compareExchange(expected: started, desired: result) else {
///         lost.abandon(.triggers(started.shown), to: started.entry, isMade: !result.failed)
///         return
///     }
/// }
/// ```
public enum TriggerSelection: Hashable, Sendable {
    private static let logger = Logger(subsystem: "MigraineLogging", category: "TriggerSelection")

    /// The entry's triggers are as the log keeps them, and nothing is said of them; the toggles are on.
    case saved(MigraineEntry)
    /// The triggers are being saved in place of the entry's; the toggles show them and are off.
    case saving(MigraineEntry, Triggers)
    // Apart from `saved`, so toggles opened over an entry say nothing until a tap changes it.
    /// The last triggers asked for were saved, and are the entry's; the toggles are on, and the screen
    /// says so.
    case changed(MigraineEntry)
    /// The last triggers asked for couldn't be saved; the toggles show the entry's, and the screen
    /// says so.
    case notSaved(MigraineEntry)

    /// The entry as the log keeps it, with the triggers saved.
    public var entry: MigraineEntry {
        switch self {
        case .saved(let entry), .saving(let entry, _), .changed(let entry), .notSaved(let entry): entry
        }
    }

    /// The triggers the toggles show: those being saved, or the entry's.
    public var shown: Triggers {
        switch self {
        case .saving(_, let chosen): chosen
        case .saved(let entry), .changed(let entry), .notSaved(let entry): entry.triggers
        }
    }

    /// Whether the triggers are being saved, which turns the toggles off.
    public var isSaving: Bool {
        switch self {
        case .saving: true
        case .saved, .changed, .notSaved: false
        }
    }

    /// Whether the last triggers asked for couldn't be saved.
    public var failed: Bool {
        switch self {
        case .notSaved: true
        case .saved, .saving, .changed: false
        }
    }

    // While a save runs, a second would race it to the log, so it is refused rather than queued: the
    // toggles are off meanwhile. Triggers the entry already holds need no save, and put away what was said
    // of the last one.
    /// The selection after the person asks for `triggers`: being saved, unless they are the entry's
    /// already or a save is running.
    ///
    /// - Parameter triggers: What the person says came before the entry.
    /// - Returns: ``saving(_:_:)`` with `triggers`; ``saved(_:)`` when the entry holds them already;
    ///   and this selection while it is saving.
    public func choosing(_ triggers: Triggers) -> TriggerSelection {
        if isSaving { return self }
        if triggers == entry.triggers { return .saved(entry) }
        return .saving(entry, triggers)
    }

    // Named for the atomic operation it mirrors, as MigraineLogState's is.
    /// Replaces this selection with `desired` if it is still `expected`, and leaves it as it is
    /// otherwise.
    ///
    /// - Parameters:
    ///   - expected: The selection the save that ended was started for.
    ///   - desired: The selection the save ended in.
    /// - Returns: Whether the selection was replaced.
    @discardableResult
    public mutating func compareExchange(expected: TriggerSelection, desired: TriggerSelection) -> Bool {
        guard self == expected else { return false }
        self = desired
        return true
    }

    // The save runs in a task of its own rather than in the screen's, for MigraineLogState's reason:
    // leaving the screen mid-save cancels the screen's task, which would drop what the person tapped
    // for without a word.
    /// Saves the triggers this selection waits on, in a task of its own that the caller's
    /// cancellation doesn't end, and says what it ended in.
    ///
    /// - Parameter log: The migraine log the triggers are saved in.
    /// - Returns: ``changed(_:)`` with the entry holding the triggers, or ``notSaved(_:)`` with the
    ///   entry as it was, after ``saving(_:_:)``; `nil` for every other selection.
    public func outcome(log: MigraineLogStore) async -> TriggerSelection? {
        guard case .saving(let entry, let triggers) = self else { return nil }
        let save = Self.save(triggers, of: entry, in: log)
        return await save.value
    }

    /// The work of saving `triggers` in place of those of `entry` in `log`, started now and not
    /// cancelled with the screen, ending in the selection the screen shows after it.
    private static func save(_ triggers: Triggers, of entry: MigraineEntry, in log: MigraineLogStore) -> Task<TriggerSelection, Never> {
        Task {
            do {
                try await log.updateTriggers(of: entry, to: triggers).execute()
                return .changed(entry.replacingTriggers(with: triggers))
            } catch let error as MigraineLogError {
                // Payload-free, so it names the failure and carries nothing the person recorded.
                logger.error("Saving the triggers failed: \(String(describing: error), privacy: .public)")
                return .notSaved(entry)
            } catch {
                // The store throws nothing else, but an error of unknown shape could carry a value.
                logger.error("Saving the triggers failed: \(String(describing: error), privacy: .private)")
                return .notSaved(entry)
            }
        }
    }
}

import Afluent
import Foundation
import HealthService
import MigraineLog
import os

// One type for what the screens and a try from LostMigraines both make, so each makes the same change.
/// A change to an entry the log holds, with the value asked for: when it started, its kind of pain, or
/// what came before it.
public enum EntryEdit: Hashable, Sendable {
    private static let logger = Logger(subsystem: "MigraineLogging", category: "EntryEdit")

    /// The entry starts at the date.
    case start(Date)
    /// The entry is of the kind.
    case kind(PainKind)
    /// The triggers came before the entry, in place of all it had.
    case triggers(Triggers)

    /// `entry` with this change made, its identifier the same.
    public func applied(to entry: MigraineEntry) -> MigraineEntry {
        switch self {
        case .start(let start): entry.replacingStart(with: start)
        case .kind(let kind): entry.replacingKind(with: kind)
        case .triggers(let triggers): entry.replacingTriggers(with: triggers)
        }
    }

    /// The work that makes this change to `entry` in `log`.
    ///
    /// - Parameters:
    ///   - entry: The entry as the log holds it, as the log finds it by its start.
    ///   - log: The migraine log.
    public func saving(on entry: MigraineEntry, in log: MigraineLogStore) -> any AsynchronousUnitOfWork<Void> {
        switch self {
        case .start(let start): log.updateStart(of: entry, to: start)
        case .kind(let kind): log.updateKind(of: entry, to: kind)
        case .triggers(let triggers): log.updateTriggers(of: entry, to: triggers)
        }
    }

    // In a task of its own for MigraineLogState's reason: a screen going away mid-save must not cancel
    // what the person asked for, and Health's copy follows there, so neither half is left undone. On the
    // main actor for LostMigraines; the log's own work isn't.
    /// Makes this change to `entry` in `log` and then, for a start or a kind, replaces Health's copy
    /// (``HealthSync/replace(_:with:health:records:on:)``), started now and not cancelled with the caller.
    ///
    /// - Parameters:
    ///   - entry: The entry as the log holds it.
    ///   - log: The migraine log.
    ///   - health: Apple Health, whose copy follows the log.
    ///   - records: The migraines not kept yet, which Health doesn't get, and those whose copy in Health
    ///     still has to be removed.
    ///   - queue: The shared queue every write to Health runs on, in order.
    /// - Returns: The work, which ends in whether the change was made.
    public func make(
        to entry: MigraineEntry,
        in log: MigraineLogStore,
        health: HealthService,
        records: HealthSyncRecords,
        queue: SerialTaskQueue
    ) -> Task<Bool, Never> {
        Task { @MainActor in
            do {
                try await saving(on: entry, in: log).execute()
            } catch let error as MigraineLogError {
                // Payload-free, so it names the failure and carries nothing the person recorded.
                Self.logger.error("Changing an entry failed: \(String(describing: error), privacy: .public)")
                return false
            } catch {
                // The store throws nothing else, but an error of unknown shape could carry a value.
                Self.logger.error("Changing an entry failed: \(String(describing: error), privacy: .private)")
                return false
            }
            if changesHealth {
                HealthSync.replace(entry, with: applied(to: entry), health: health, records: records, on: queue)
            }
            return true
        }
    }

    /// Whether Health's copy of an entry holds what this changes: its start or its kind, never what came before it.
    private var changesHealth: Bool {
        switch self {
        case .start, .kind: true
        case .triggers: false
        }
    }
}

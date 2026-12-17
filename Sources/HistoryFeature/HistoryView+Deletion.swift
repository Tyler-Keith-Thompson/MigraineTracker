import Afluent
import HealthService
import MigraineLog
import MigraineLogging
import os

// Its own file, so the screen's stays short; the screen alone uses it.
extension HistoryView {
    /// Where deleting a migraine stands.
    enum Deletion: Hashable {
        nonisolated private static let logger = Logger(subsystem: "HistoryFeature", category: "HistoryView.Deletion")

        /// Nothing being deleted; the Delete buttons are on.
        case idle
        /// The person tapped Delete on the entry and is being asked whether to delete it.
        case confirming(MigraineEntry)
        /// The entry is being removed; the Delete buttons are off.
        case deleting(MigraineEntry)
        /// The last entry the person confirmed couldn't be removed; the screen says so.
        case failed

        /// The entry the person is being asked about, or nil when nothing is asked.
        var confirming: MigraineEntry? {
            if case .confirming(let entry) = self { entry } else { nil }
        }

        /// Whether an entry is being removed.
        var isDeleting: Bool {
            if case .deleting = self { true } else { false }
        }

        // The removal runs in a task of its own rather than in the screen's: going to another screen
        // mid-removal cancels the screen's task, which would cancel the removal the person confirmed.
        // Only what the screen shows after it belongs to the screen. An entry the log no longer holds is
        // what the person asked for, so it counts as deleted.
        /// The work of removing `entry` from `log`, started now and not cancelled with the screen, ending
        /// in where the deletion stands after it. Once removed, the entry is removed from `health` too, on
        /// `queue` after any earlier write there, which the deletion doesn't wait for (``HealthSync``).
        static func removing(
            _ entry: MigraineEntry,
            from log: MigraineLogStore,
            health: HealthService,
            queue: SerialTaskQueue
        ) -> Task<Deletion, Never> {
            Task {
                do {
                    try await log.remove(entry).execute()
                    HealthSync.delete(entry, from: health, on: queue)
                    return .idle
                } catch MigraineLogError.entryNotFound {
                    logger.notice("The migraine to delete was no longer in the log")
                    HealthSync.delete(entry, from: health, on: queue)
                    return .idle
                } catch let error as MigraineLogError {
                    // Payload-free, so it names the failure and carries nothing the person recorded.
                    logger.error("Deleting a migraine failed: \(String(describing: error), privacy: .public)")
                    return .failed
                } catch {
                    // The store throws nothing else, but an error of unknown shape could carry a value.
                    logger.error("Deleting a migraine failed: \(String(describing: error), privacy: .private)")
                    return .failed
                }
            }
        }
    }
}

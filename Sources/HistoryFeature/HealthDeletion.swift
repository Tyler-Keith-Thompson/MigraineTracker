import Afluent
import HealthService
import MigraineLog
import os

// Best effort, as a job on the shared Health queue (Container.healthWriteQueue) that nothing waits
// for, as the home screen's HealthSync does: a few lines duplicated rather than a module both
// screens would depend on for them. The queue runs every write to Health one at a time, in order,
// so a removal never lands before a save of the same migraine the home screen asked for earlier.
// Health is a copy of the log, and a refused, missing or failed removal there changes nothing the
// screen says. Like the log's removal, it isn't cancelled when the screen goes away. The job is
// given the service it calls, since it runs in the queue's own task.
/// The history screen's deletions, copied into Apple Health.
enum HealthDeletion {
    private static let logger = Logger(subsystem: "HistoryFeature", category: "HealthDeletion")

    /// Removes `entry` from Health, on `queue` after every write asked for before it.
    nonisolated static func delete(_ entry: MigraineEntry, from health: HealthService, on queue: SerialTaskQueue) {
        queue.enqueueWithoutWaiting {
            do {
                try await health.delete(entry).execute()
            } catch is CancellationError {
                return
            } catch HealthServiceError.notAuthorized, HealthServiceError.unavailable {
                // The person said no, or the device has no Health data: the app working as asked.
                logger.debug("Health didn't get a migraine's removal: access is off or missing")
            } catch let error as HealthServiceError {
                // Payload-free, so it names the failure and carries nothing the person recorded.
                logger.notice("Health didn't get a migraine's removal: \(String(describing: error), privacy: .public)")
            } catch {
                // The service throws nothing else, but an error of unknown shape could carry a value.
                logger.notice("Health didn't get a migraine's removal: \(String(describing: error), privacy: .private)")
            }
        }
    }
}

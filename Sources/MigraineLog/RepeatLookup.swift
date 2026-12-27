import Afluent
import Clocks
import Foundation
import os

// Here rather than in the home screen: Siri asks about a probable repeat as well, on the iPhone and on the
// watch, and all three must look through the log the same way.
/// The look through the log for an entry a new one probably repeats, made before the new one is saved.
package enum RepeatLookup {
    private static let logger = Logger(subsystem: "MigraineLog", category: "RepeatLookup")

    // The sequence's timeout rather than the unit of work's: that one waits for the read to end once
    // it is cancelled, so a store that ignores cancellation would hold the save up.
    // A failed or late read counts as no repeat: an entry logged twice can be deleted, and one never
    // logged is lost. A save that then fails says so itself.
    /// The newest entry in `log` that `entry` probably repeats, or `nil` when there is none, the log
    /// can't be read, the read is cancelled, or it doesn't answer within `limit` on `clock`.
    ///
    /// - Parameters:
    ///   - entry: The entry about to be saved.
    ///   - log: The migraine log to look through.
    ///   - limit: How long the log is waited for before the entry is saved without a question.
    ///   - clock: The clock the limit runs on.
    package static func newestRepeat(
        of entry: MigraineEntry,
        in log: MigraineLogStore,
        within limit: Duration,
        clock: AnyClock<Duration>
    ) async -> MigraineEntry? {
        let window = DateInterval(
            start: entry.start.addingTimeInterval(-MigraineEntry.repeatWindow),
            end: entry.start.addingTimeInterval(MigraineEntry.repeatWindow)
        )
        do {
            let reads = log.entries(in: window).eraseToAnyUnitOfWork().toAsyncSequence().timeout(limit, clock: clock)
            for try await entries in reads {
                return entries
                    .filter { $0.isProbablyRepeated(by: entry.kind, at: entry.start) }
                    .max { $0.start < $1.start }
            }
        } catch is CancellationError {
            logger.debug("Looking through the log before a save was cancelled")
        } catch is TimeoutError {
            logger.notice("The log didn't answer within \(String(describing: limit), privacy: .public), so the save goes on without it")
        } catch let error as MigraineLogError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            logger.notice("Reading the log before a save failed, so the save goes on: \(String(describing: error), privacy: .public)")
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            logger.notice("Reading the log before a save failed, so the save goes on: \(String(describing: error), privacy: .private)")
        }
        return nil
    }
}

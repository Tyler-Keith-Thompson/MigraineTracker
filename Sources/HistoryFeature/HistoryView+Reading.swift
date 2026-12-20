import Foundation
import MigraineLog
import os

// Its own file, so the screen's stays short; the screen alone uses it.
extension HistoryView.ViewState {
    nonisolated private static let logger = Logger(subsystem: "HistoryFeature", category: "HistoryView.ViewState")

    // Up to `now`, which is never before the year 1 by the log's clock, so the interval's end is never
    // before its start. The entry just removed is left out of the categories a failed read keeps: the
    // list still holds it, and the words mustn't name a kind the log no longer holds.
    /// What the screen shows once `log` is read again: its entries up to `now`, newest first, or, when
    /// the read fails, the categories `previous` held less those only `removed` held; nil when the
    /// read was cancelled.
    static func reading(
        _ log: MigraineLogStore,
        upTo now: Date,
        after previous: Self,
        removing removed: MigraineEntry?
    ) async -> Self? {
        do {
            let entries = try await log.entries(in: DateInterval(start: .distantPast, end: now)).execute()
            return entries.isEmpty ? .empty : .entries(entries.reversed())
        } catch is CancellationError {
            return nil
        } catch let error as MigraineLogError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            logger.error("Reading the migraines failed: \(String(describing: error), privacy: .public)")
            return .failed(previous.lastReadCategories(removing: removed))
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            logger.error("Reading the migraines failed: \(String(describing: error), privacy: .private)")
            return .failed(previous.lastReadCategories(removing: removed))
        }
    }
}

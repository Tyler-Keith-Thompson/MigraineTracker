import Foundation
import os
import SwiftData

extension PressureHistoryModelActor {
    private static let removalLogger = Logger(subsystem: "PressureHistory", category: "PressureHistoryRemoval")

    // A batch delete of each model: SwiftData deletes the rows in the store at once, with no
    // record fetched or opened and nothing left for a save to write, so the work is one statement a
    // kind however long the history. Each kind goes in one statement, so a failure part way keeps
    // whole kinds. Rejected: fetching every record and deleting it in one save, which would remove
    // both kinds or neither but load the whole history (months of a reading a minute) into memory.
    /// Removes every reading, then every hourly summary.
    ///
    /// - Throws: ``PressureHistoryError/cannotSave`` when the store can't be written; the summaries
    ///   are then kept, and so are the readings when they were the ones that couldn't be removed.
    func removeAll() throws(PressureHistoryError) {
        do {
            try modelContext.delete(model: SealedPressureReading.self)
            try modelContext.delete(model: SealedHourlyPressure.self)
        } catch {
            let error = error as NSError
            Self.removalLogger.error("Removing every record failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
    }
}

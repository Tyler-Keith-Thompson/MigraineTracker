import Foundation
import os
import SwiftData

extension PressureHistoryModelActor {
    private static let removalLogger = Logger(subsystem: "PressureHistory", category: "PressureHistoryRemoval")

    // A batch delete of each model, saved before the next: SwiftData documents the rows as leaving
    // the store at the save, with no record fetched or opened, so the work is one statement a kind
    // however long the history. Each kind is saved on its own, so a failure part way keeps whole
    // kinds, and a failed save is rolled back so its deletes don't go out with a later save.
    // Rejected: fetching every record and deleting it in one save, which would remove both kinds or
    // neither but load the whole history (months of a reading a minute) into memory.
    /// Removes every reading, then every hourly summary.
    ///
    /// - Throws: ``PressureHistoryError/cannotSave`` when the store can't be written; the summaries
    ///   are then kept, and so are the readings when they were the ones that couldn't be removed.
    func removeAll() throws(PressureHistoryError) {
        do {
            try modelContext.delete(model: SealedPressureReading.self)
            try modelContext.save()
            try modelContext.delete(model: SealedHourlyPressure.self)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            let error = error as NSError
            Self.removalLogger.error("Removing every record failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
    }
}

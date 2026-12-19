import Foundation
import os
import SwiftData

extension MigraineLogModelActor {
    private static let removalLogger = Logger(subsystem: "MigraineLog", category: "MigraineLogRemoval")

    // A batch delete, then a save: SwiftData documents the rows as leaving the store at the save,
    // in one statement, with no entry fetched or opened (so damaged ones go too). A failed save is
    // rolled back so its deletes don't go out with a later save.
    /// Removes every kept entry, or none of them.
    ///
    /// - Throws: ``MigraineLogError/cannotSave`` when the store can't be written; every entry is
    ///   then kept.
    func removeAll() throws(MigraineLogError) {
        do {
            try modelContext.delete(model: SealedMigraineEntry.self)
            try modelContext.save()
        } catch {
            modelContext.rollback()
            let error = error as NSError
            Self.removalLogger.error("Removing every entry failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
    }
}

import Foundation
import os
import SwiftData

extension MigraineLogModelActor {
    private static let removalLogger = Logger(subsystem: "MigraineLog", category: "MigraineLogRemoval")

    // A batch delete: SwiftData deletes the rows in the store at once, in one statement, with no
    // entry fetched or opened (so damaged ones go too) and nothing left for a save to write.
    /// Removes every kept entry, or none of them.
    ///
    /// - Throws: ``MigraineLogError/cannotSave`` when the store can't be written; every entry is
    ///   then kept.
    func removeAll() throws(MigraineLogError) {
        do {
            try modelContext.delete(model: SealedMigraineEntry.self)
        } catch {
            let error = error as NSError
            Self.removalLogger.error("Removing every entry failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
    }
}

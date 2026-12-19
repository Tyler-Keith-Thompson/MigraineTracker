import SwiftData

// Through the model actor's own context once the store is opened, rather than a second one, so the
// deletes and their save are the ones every later read and write sees, and no object this context
// holds outlives the row a second context removed.
extension MigraineLogModelActor {
    /// Whether the store holds a record sealed under a key `dataKeys` doesn't hold.
    ///
    /// - Parameter dataKeys: Where the keys this device holds come from.
    /// - Throws: What RecordsUnderMissingKeys/init(in:dataKeys:) throws.
    func holdsRecordsUnderMissingKeys(dataKeys: any MigraineLogDataKeySource) throws(MigraineLogError) -> Bool {
        try RecordsUnderMissingKeys(in: modelContext, dataKeys: dataKeys).exist
    }

    /// Removes every record sealed under a key `dataKeys` doesn't hold.
    ///
    /// - Parameter dataKeys: Where the keys this device holds come from.
    /// - Throws: What RecordsUnderMissingKeys/init(in:dataKeys:) and
    ///   RecordsUnderMissingKeys/remove(from:) throw.
    func removeRecordsUnderMissingKeys(dataKeys: any MigraineLogDataKeySource) throws(MigraineLogError) {
        try RecordsUnderMissingKeys(in: modelContext, dataKeys: dataKeys).remove(from: modelContext)
    }
}

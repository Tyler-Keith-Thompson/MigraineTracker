import Foundation
import os
import SwiftData

// As PressureHistory's does, for one model (repeated rather than shared;
// MigraineLogDataKeySource.swift says why): found a key at a time, each fetch asking for one record
// under a key not seen yet, so the work is a fetch for each key the log names rather than a read of
// every record.
/// The keys a log's records are sealed under that this device doesn't hold: no call can open those
/// records, and no key made now ever will.
struct RecordsUnderMissingKeys {
    private static let logger = Logger(subsystem: "MigraineLog", category: "RecordsUnderMissingKeys")

    /// The identifiers of the missing keys, in the order they were found; none when this device holds
    /// the key of every record.
    let keyIdentifiers: [Data]

    /// Whether the log holds a record under a key this device doesn't hold.
    var exist: Bool { !keyIdentifiers.isEmpty }

    /// The missing keys of the records `context` reads, entries and tombstones alike.
    ///
    /// - Parameters:
    ///   - context: The context over the store.
    ///   - dataKeys: Where the keys this device holds come from.
    /// - Throws: ``MigraineLogError/cannotFetch`` when the store can't be read, or
    ///   ``MigraineLogError/cannotUnwrapDataKey`` or ``MigraineLogError/dataKeyUnavailable`` when the
    ///   keys held can't be read.
    init(in context: ModelContext, dataKeys: any MigraineLogDataKeySource) throws(MigraineLogError) {
        var seen: [Data] = []
        var missing: [Data] = []
        do {
            while let identifier = try Self.firstKey(besides: seen, in: context) {
                seen.append(identifier)
                if try !Self.holds(identifier, in: dataKeys) {
                    missing.append(identifier)
                }
            }
        } catch let error as MigraineLogError {
            throw error
        } catch {
            let error = error as NSError
            Self.logger.error("Finding the records' keys failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotFetch
        }
        keyIdentifiers = missing
    }

    // A batch delete a key, with no record fetched or opened, then one save, which is when SwiftData
    // takes the rows out of the store. No tombstone is left, so the person's other devices are told
    // nothing. A failure keeps every record, which a later removal finds again.
    /// Removes every record sealed under a missing key from the store `context` writes.
    ///
    /// - Parameter context: The context over the store.
    /// - Throws: ``MigraineLogError/cannotSave`` when the store can't be written.
    func remove(from context: ModelContext) throws(MigraineLogError) {
        do {
            for identifier in keyIdentifiers {
                try context.delete(model: SealedMigraineEntry.self, where: #Predicate { $0.keyIdentifier == identifier })
            }
            try context.save()
        } catch {
            // Unsaved deletes would otherwise go out with the next save of whatever shares the
            // context, so a removal that failed would happen after all.
            context.rollback()
            let error = error as NSError
            Self.logger.error("Removing records under a missing key failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
    }
}

extension RecordsUnderMissingKeys {
    /// The key of a record sealed under none of `seen`, nil when every record is.
    fileprivate static func firstKey(besides seen: [Data], in context: ModelContext) throws -> Data? {
        var descriptor = FetchDescriptor<SealedMigraineEntry>(predicate: #Predicate { !seen.contains($0.keyIdentifier) })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.keyIdentifier
    }

    /// Whether this device holds the key `identifier` names.
    fileprivate static func holds(_ identifier: Data, in dataKeys: any MigraineLogDataKeySource) throws(MigraineLogError) -> Bool {
        do throws(MigraineLogError) {
            _ = try dataKeys.dataKey(identifiedBy: identifier)
            return true
        } catch .wrongDataKey {
            return false
        }
    }
}

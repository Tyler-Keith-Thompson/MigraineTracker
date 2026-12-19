import Foundation
import os
import SwiftData

// Found a key at a time, each fetch asking for one record under a key not seen yet, so the work is a
// fetch for each key the store names (a handful at most: a device holds up to 64) rather than a read
// of every record's key, which for months of a reading a minute would load the whole history.
// Rejected: fetching every record's key identifier alone, which still makes an object a record.
/// The keys a store's records are sealed under that this device doesn't hold: no call can open those
/// records, and no key made now ever will.
struct RecordsUnderMissingKeys {
    private static let logger = Logger(subsystem: "PressureHistory", category: "RecordsUnderMissingKeys")

    /// The identifiers of the missing keys, in the order they were found; none when this device holds
    /// the key of every record.
    let keyIdentifiers: [Data]

    /// Whether the store holds a record under a key this device doesn't hold.
    var exist: Bool { !keyIdentifiers.isEmpty }

    /// The missing keys of the records `context` reads, readings and summaries alike.
    ///
    /// - Parameters:
    ///   - context: The context over the store.
    ///   - dataKeys: Where the keys this device holds come from.
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read, or
    ///   ``PressureHistoryError/cannotUnwrapDataKey`` or ``PressureHistoryError/dataKeyUnavailable``
    ///   when the keys held can't be read.
    init(in context: ModelContext, dataKeys: any PressureHistoryDataKeySource) throws(PressureHistoryError) {
        var seen: [Data] = []
        var missing: [Data] = []
        do {
            while let identifier = try Self.firstReadingKey(besides: seen, in: context) ?? Self.firstSummaryKey(besides: seen, in: context) {
                seen.append(identifier)
                if try !Self.holds(identifier, in: dataKeys) {
                    missing.append(identifier)
                }
            }
        } catch let error as PressureHistoryError {
            throw error
        } catch {
            let error = error as NSError
            Self.logger.error("Finding the records' keys failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotFetch
        }
        keyIdentifiers = missing
    }

    // A batch delete a key and kind, with no record fetched or opened, then one save, which is when
    // SwiftData takes the rows out of the store. A failure keeps every record, which a later removal
    // finds again.
    /// Removes every reading and summary sealed under a missing key from the store `context` writes.
    ///
    /// - Parameter context: The context over the store.
    /// - Throws: ``PressureHistoryError/cannotSave`` when the store can't be written.
    func remove(from context: ModelContext) throws(PressureHistoryError) {
        do {
            for identifier in keyIdentifiers {
                try context.delete(model: SealedPressureReading.self, where: #Predicate { $0.keyIdentifier == identifier })
                try context.delete(model: SealedHourlyPressure.self, where: #Predicate { $0.keyIdentifier == identifier })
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
    /// The key of a reading sealed under none of `seen`, nil when every reading is.
    fileprivate static func firstReadingKey(besides seen: [Data], in context: ModelContext) throws -> Data? {
        var descriptor = FetchDescriptor<SealedPressureReading>(predicate: #Predicate { !seen.contains($0.keyIdentifier) })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.keyIdentifier
    }

    /// The key of a summary sealed under none of `seen`, nil when every summary is.
    fileprivate static func firstSummaryKey(besides seen: [Data], in context: ModelContext) throws -> Data? {
        var descriptor = FetchDescriptor<SealedHourlyPressure>(predicate: #Predicate { !seen.contains($0.keyIdentifier) })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first?.keyIdentifier
    }

    /// Whether this device holds the key `identifier` names.
    fileprivate static func holds(_ identifier: Data, in dataKeys: any PressureHistoryDataKeySource) throws(PressureHistoryError) -> Bool {
        do throws(PressureHistoryError) {
            _ = try dataKeys.dataKey(identifiedBy: identifier)
            return true
        } catch .wrongDataKey {
            return false
        }
    }
}

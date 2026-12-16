import EnvelopeEncryption
import Foundation
import os
import SwiftData

// An actor because a ModelContext isn't Sendable and must be used from one place at a time: its
// own serial executor runs the context, so entries from any caller are sealed, written and read in
// turn, off the main actor. A Mutex would block a caller's thread for every SQLite round trip, which
// only pays if the hops ever cost more than the disk does.
// ModelActor by hand rather than @ModelActor, whose generated initializer takes the container
// alone, leaving no way to hand the actor its data key.
/// The store's one model context, which every read and write goes through, sealing and opening
/// each entry with the store's data key.
actor MigraineLogModelActor: ModelActor {
    private static let logger = Logger(subsystem: "MigraineLog", category: "MigraineLogModelActor")

    nonisolated let modelExecutor: any ModelExecutor
    nonisolated let modelContainer: ModelContainer
    private let dataKey: DataKey

    /// The model actor over `modelContainer`, sealing and opening entries with `dataKey`.
    init(modelContainer: ModelContainer, dataKey: DataKey) {
        modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
        self.modelContainer = modelContainer
        self.dataKey = dataKey
    }

    /// Saves `entry`.
    ///
    /// - Throws: ``MigraineLogError/cannotSave`` when it can't be sealed or the store can't be
    ///   written; the entry is then dropped.
    func append(_ entry: MigraineEntry) throws(MigraineLogError) {
        modelContext.insert(try SealedMigraineEntry(entry, sealedWith: dataKey))
        do {
            try modelContext.save()
        } catch {
            // An unsaved insert would otherwise show up in later fetches and go out with the next
            // save, so a failed append would keep its entry after all.
            modelContext.rollback()
            let error = error as NSError
            Self.logger.error("Saving an entry failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
    }

    /// The kept entries that started within `interval`, its start and end included, earliest
    /// first.
    ///
    /// - Parameter interval: The span of time to read.
    /// - Returns: The entries, in order of their start.
    /// - Throws: ``MigraineLogError/cannotFetch`` when the store can't be read,
    ///   ``MigraineLogError/wrongDataKey`` when an entry in it was sealed under another key, or
    ///   ``MigraineLogError/damagedEntry`` when one was changed after it was sealed.
    func entries(in interval: DateInterval) throws(MigraineLogError) -> [MigraineEntry] {
        let start = interval.start
        let end = interval.end
        let firstHour = SealedMigraineEntry.hour(of: start)
        let lastHour = SealedMigraineEntry.hour(of: end)
        let descriptor = FetchDescriptor<SealedMigraineEntry>(
            predicate: #Predicate { $0.hour >= firstHour && $0.hour <= lastHour }
        )
        let records: [SealedMigraineEntry]
        do {
            records = try modelContext.fetch(descriptor)
        } catch {
            let error = error as NSError
            Self.logger.error("Fetching entries failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotFetch
        }
        let dataKey = dataKey
        // The hours at the range's ends hold entries outside it too, so each is checked against
        // the exact start it opens with.
        return try records
            .map { record throws(MigraineLogError) in try record.entry(openedWith: dataKey) }
            .filter { $0.start >= start && $0.start <= end }
            .sorted { $0.start < $1.start }
    }
}

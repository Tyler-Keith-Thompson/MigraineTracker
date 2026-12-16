import BarometerService
import EnvelopeEncryption
import Foundation
import os
import SwiftData

// An actor because a ModelContext isn't Sendable and must be used from one place at a time: its
// own serial executor runs the context, so readings from any caller are sealed, written and read
// in turn, off the main actor. A Mutex would block a caller's thread for every SQLite round trip,
// which only pays if the hops ever cost more than the disk does.
// ModelActor by hand rather than @ModelActor, whose generated initializer takes the container
// alone, leaving no way to hand the actor its data key.
/// The store's one model context, which every read and write goes through, sealing and opening
/// each reading with the store's data key.
actor PressureHistoryModelActor: ModelActor {
    private static let logger = Logger(subsystem: "PressureHistory", category: "PressureHistoryModelActor")

    nonisolated let modelExecutor: any ModelExecutor
    nonisolated let modelContainer: ModelContainer
    private let dataKey: DataKey

    /// The model actor over `modelContainer`, sealing and opening readings with `dataKey`.
    init(modelContainer: ModelContainer, dataKey: DataKey) {
        modelExecutor = DefaultSerialModelExecutor(modelContext: ModelContext(modelContainer))
        self.modelContainer = modelContainer
        self.dataKey = dataKey
    }

    /// Saves `readings`, or none of them.
    ///
    /// - Parameter readings: The readings to keep, in any order.
    /// - Throws: ``PressureHistoryError/cannotSave`` when they can't be sealed or the store can't
    ///   be written; the readings are then dropped.
    func append(_ readings: [PressureReading]) throws(PressureHistoryError) {
        let dataKey = dataKey
        // Every reading is sealed before any is inserted, so one that can't be leaves nothing
        // behind to roll back.
        let sealed = try readings.map { reading throws(PressureHistoryError) in
            try SealedPressureReading(reading, sealedWith: dataKey)
        }
        for reading in sealed {
            modelContext.insert(reading)
        }
        do {
            try modelContext.save()
        } catch {
            // Unsaved inserts would otherwise show up in later fetches and go out with the next
            // save, so a failed append would keep its readings after all.
            modelContext.rollback()
            let error = error as NSError
            Self.logger.error("Saving readings failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotSave
        }
    }

    /// The kept readings taken within `interval`, its start and end included, oldest first.
    ///
    /// - Parameter interval: The span of time to read.
    /// - Returns: The readings, in time order.
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read,
    ///   ``PressureHistoryError/wrongDataKey`` when a reading in it was sealed under another key,
    ///   or ``PressureHistoryError/damagedReading`` when one was changed after it was sealed.
    func readings(in interval: DateInterval) throws(PressureHistoryError) -> [PressureReading] {
        let start = interval.start
        let end = interval.end
        let firstHour = SealedPressureReading.hour(of: start)
        let lastHour = SealedPressureReading.hour(of: end)
        let descriptor = FetchDescriptor<SealedPressureReading>(
            predicate: #Predicate { $0.hour >= firstHour && $0.hour <= lastHour }
        )
        let records: [SealedPressureReading]
        do {
            records = try modelContext.fetch(descriptor)
        } catch {
            let error = error as NSError
            Self.logger.error("Fetching readings failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotFetch
        }
        let dataKey = dataKey
        // The hours at the range's ends hold readings outside it too, so each is checked against
        // the exact time it opens with.
        return try records
            .map { record throws(PressureHistoryError) in try record.reading(openedWith: dataKey) }
            .compactMap(\.self)
            .filter { $0.timestamp >= start && $0.timestamp <= end }
            .sorted { $0.timestamp < $1.timestamp }
    }
}

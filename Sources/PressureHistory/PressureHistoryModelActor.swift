import BarometerService
import Foundation
import os
import SwiftData

// An actor because a ModelContext isn't Sendable and must be used from one place at a time:
// @ModelActor gives this one its own serial executor, so readings from any caller are written and
// read in turn, off the main actor. A Mutex would block a caller's thread for every SQLite round
// trip, which only pays if the hops ever cost more than the disk does.
/// The store's one model context, which every read and write goes through.
@ModelActor
actor PressureHistoryModelActor {
    private static let logger = Logger(subsystem: "PressureHistory", category: "PressureHistoryModelActor")

    /// Saves `readings`, or none of them.
    ///
    /// - Parameter readings: The readings to keep, in any order.
    /// - Throws: ``PressureHistoryError/cannotSave`` when the store can't be written; the
    ///   readings are then dropped.
    func append(_ readings: [PressureReading]) throws(PressureHistoryError) {
        for reading in readings {
            modelContext.insert(StoredPressureReading(reading))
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
    /// - Throws: ``PressureHistoryError/cannotFetch`` when the store can't be read.
    func readings(in interval: DateInterval) throws(PressureHistoryError) -> [PressureReading] {
        let start = interval.start
        let end = interval.end
        let descriptor = FetchDescriptor<StoredPressureReading>(
            predicate: #Predicate { $0.timestamp >= start && $0.timestamp <= end },
            sortBy: [SortDescriptor(\.timestamp)]
        )
        do {
            return try modelContext.fetch(descriptor).compactMap(PressureReading.init)
        } catch {
            let error = error as NSError
            Self.logger.error("Fetching readings failed: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
            throw .cannotFetch
        }
    }
}

extension PressureReading {
    // Nil for a source this version doesn't know, such as one a later version synced in: the
    // reading is left out rather than failing the whole query.
    /// The reading `stored` holds, or nil when its source isn't one this version knows.
    fileprivate init?(_ stored: StoredPressureReading) {
        guard let source = PressureSource(rawValue: stored.source) else { return nil }
        self.init(
            pressure: Measurement(value: stored.kilopascals, unit: UnitPressure.kilopascals),
            timestamp: stored.timestamp,
            source: source,
            location: Coordinate(latitude: stored.latitude, longitude: stored.longitude)
        )
    }
}

extension Coordinate {
    // Both or neither: the store writes the two together, so one without the other is a record no
    // version of the app wrote, and a point with half its position is no point.
    /// The point `latitude` and `longitude` give, or nil unless both are there.
    fileprivate init?(latitude: Double?, longitude: Double?) {
        guard let latitude, let longitude else { return nil }
        self.init(latitude: latitude, longitude: longitude)
    }
}

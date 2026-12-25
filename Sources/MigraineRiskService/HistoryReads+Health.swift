import Foundation
import HealthService
import os
import TrainingSetModule
import WatchMovement

// Apart from HistoryReads, which holds the reads' cache, as each read is a static function of its
// arguments alone and `leavesOut` reads no cache.
extension HistoryReads {
    /// The Health data of `hours` and the span before them the training set looks back over, or
    /// `nil` when it can't be read.
    ///
    /// - Throws: `CancellationError` alone, when the read was cancelled.
    static func healthSamples(of hours: Range<Date>, from healthService: HealthService) async throws -> HealthSamples? {
        let span = DateInterval(start: hours.lowerBound.addingTimeInterval(-TrainingSet.healthLookBack), end: hours.upperBound)
        do {
            return try await healthService.healthSamples(in: span).execute()
        } catch is CancellationError {
            logger.debug("Reading Health for the risk was cancelled")
            throw CancellationError()
        } catch {
            // A HealthServiceError, payload-free, or nothing else.
            logger.notice("Reading Health for the risk failed, so it is left out: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// The watch's movement over `hours` and the span before them the training set looks back over,
    /// or `nil` when it can't be read.
    ///
    /// - Throws: `CancellationError` alone, when the read was cancelled.
    static func movementHours(of hours: Range<Date>, from store: MovementHourStore) async throws -> [ReceivedMovementHour]? {
        let span = DateInterval(start: hours.lowerBound.addingTimeInterval(-TrainingSet.movementLookBack), end: hours.upperBound)
        do {
            return try await store.hours(in: span).execute()
        } catch is CancellationError {
            logger.debug("Reading the watch's records for the risk was cancelled")
            throw CancellationError()
        } catch {
            // A MovementHourStoreError, payload-free, or nothing else.
            logger.notice("Reading the watch's records failed, so they are left out: \(String(describing: error), privacy: .public)")
            return nil
        }
    }

    /// Whether `health`, a read of the Health data, left something out that may read the next time:
    /// the whole read failed (`nil`), or it left out other kinds or doses than the last partial read.
    func leavesOut(_ health: HealthSamples?) -> Bool {
        guard let health else { return true }
        guard let gaps = HealthReadGaps(health) else { return false }
        return !lastHealthReadGaps.repeats(gaps)
    }
}

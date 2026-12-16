import Afluent
import BarometerService
import LocationService
import os
import PressureHistory
import PressureTrend

/// The barometer's readings as the home screen shows them: each with the trend at its time, and
/// each kept in the pressure history, with roughly where it was taken, as it arrives.
struct LiveReadings {
    private static let logger = Logger(subsystem: "HomeFeature", category: "LiveReadings")
    /// The barometer's readings.
    let readings: PressureReadings
    /// The history the trend is read from and each reading is kept in.
    let historyStore: PressureHistoryStore
    /// Where each reading was taken, when the person has let the app know.
    let locationService: LocationService

    /// What the screen is told: a reading with the trend at its time, or the error the readings
    /// ended with.
    enum Update: Equatable {
        case reading(PressureReading, PressureTendency)
        case ended(BarometerError)
    }

    /// What reaches the loop in ``run(isolation:show:)``: a reading, what a read of the history
    /// returned (`nil` when it failed), or the error the readings ended with.
    private enum Event: Sendable {
        case reading(PressureReading)
        case history([PressureReading]?)
        case ended(BarometerError)
    }

    // Each save, with the location it waits for, runs as a child of a discarding task group rather
    // than inline, so a slow lookup or store never holds the next reading back from the screen, and
    // rather than as a Task of its own, so cancelling the run cancels the saves still running along
    // with the readings.
    //
    // The history is read in a child of the same group, so the first reading shows at once, with
    // the trend unknown, while the store decrypts a day of readings. The readings and what the read
    // returns come to the loop as events through one stream, and RecentReadings folds them in the
    // order they come; a read that fails or is cancelled leaves the readings going. It is read at
    // the first reading, for the span before it (and once more at the next reading when that read
    // fails; see RecentReadings), and the readings after it are added in memory rather than read
    // back from the store each time. Read at the first reading rather than when the run starts, so
    // the trend is worked out at the time of the newest reading without asking a clock.
    /// Reads the readings until they end or the task is cancelled, calling `show` with each, and
    /// again when the history's answer changes the trend.
    ///
    /// - Parameters:
    ///   - isolation: The actor `show` is called on.
    ///   - show: Called with each update, in order.
    func run(isolation: isolated (any Actor)? = #isolation, show: (Update) -> Void) async {
        let readings = readings
        let historyStore = historyStore
        let locationService = locationService
        let (events, continuation) = AsyncStream.makeStream(of: Event.self)
        await withDiscardingTaskGroup { group in
            group.addTask {
                do throws(BarometerError) {
                    for try await reading in readings {
                        continuation.yield(.reading(reading))
                    }
                } catch {
                    continuation.yield(.ended(error))
                }
            }
            var recent: RecentReadings?
            for await event in events {
                switch event {
                case .reading(let reading):
                    var current = recent?.adding(reading) ?? RecentReadings(reading)
                    if current.needsHistory {
                        // A snapshot: weather readings the history gains while the screen shows
                        // aren't read, so after half an hour on screen the trend goes unknown until
                        // the screen appears again. A live feed of them is MT-39's.
                        let read = historyStore.readings(in: RecentReadings.historySpan(before: reading))
                        current = current.readingHistory()
                        group.addTask {
                            continuation.yield(.history(await RecentReadings.history(from: read)))
                        }
                    }
                    recent = current
                    show(.reading(reading, current.tendency))
                    group.addTask {
                        await Self.save(reading, locatedBy: locationService, to: historyStore)
                    }
                case .history(let earlier):
                    guard let current = recent?.merging(earlier) else { continue }
                    recent = current
                    show(.reading(current.newest, current.tendency))
                case .ended(let error):
                    show(.ended(error))
                    // The saves and a history read still running finish in the group; the read's
                    // answer has nothing left to change.
                    continuation.finish()
                }
            }
        }
    }

    // A failed save is logged and the screen goes on showing the reading: the person can do nothing
    // about it, and the next reading tries again. A reading with no location (the person said no, or
    // the device couldn't tell) is still kept, just without the place.
    private static func save(
        _ reading: PressureReading,
        locatedBy locationService: LocationService,
        to historyStore: PressureHistoryStore
    ) async {
        let location = try? await locationService.currentLocation().execute()
        let located = reading.located(at: location.map(BarometerService::Coordinate.init))
        do {
            try await historyStore.append([located]).execute()
        } catch is CancellationError {
            logger.debug("Saving a reading was cancelled")
        } catch let error as PressureHistoryError {
            // Payload-free, so it names the failure and carries nothing the person recorded.
            logger.error("Saving a reading failed: \(String(describing: error), privacy: .public)")
        } catch {
            // The store throws nothing else, but an error of unknown shape could carry a value.
            logger.error("Saving a reading failed: \(String(describing: error), privacy: .private)")
        }
    }
}

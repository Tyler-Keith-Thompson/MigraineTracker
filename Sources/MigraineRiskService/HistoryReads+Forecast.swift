import Afluent
import BarometerService
import Clocks
import Foundation
import LocationService
import os
import PressureHistory
import Telemetry
import WeatherHistory

// Apart from HistoryReads, which holds the reads' cache, as the forecast read is a static function
// of its arguments alone, held to the day ahead.
extension HistoryReads {
    private static let forecastLogger = Logger(subsystem: "MigraineRiskService", category: "HistoryReads")

    /// How long the forecast is waited for before the risk is worked out without it.
    static let forecastTimeout = Duration.seconds(10)

    // A day: the risk is for the next 24 hours, a hunch looks 12 ahead and the match compares up to
    // 24, and a forecast past a day is much less reliable, so no notification rests on its later
    // hours (MT-99). Open-Meteo answers seven days, which History still draws.
    /// How far after now a forecast hour is read for a risk or a notification: 24 hours, that hour
    /// included.
    static let forecastHorizon: TimeInterval = 24 * 60 * 60

    /// The readings of `readings` at most ``forecastHorizon`` after `now`.
    static func withinHorizon(_ readings: [PressureReading], of now: Date) -> [PressureReading] {
        readings.filter { $0.timestamp <= now.addingTimeInterval(forecastHorizon) }
    }

    // The newest weather reading rather than the newest hour of the three the risk may be read from:
    // an older hour has an example only when no newer one does, so the forecast from the newest is
    // the one every example the reads build can need. The weather's alone, as the barometer's
    // readings, often newer, don't stand for an hour's weather.
    /// Where the forecast is read from for `entries`, the history up to `now`: the time of their
    /// newest weather reading, or `now` when they hold none.
    static func forecastStart(after entries: [PressureHistoryEntry], at now: Date) -> Date {
        let newest = entries.lazy.compactMap { entry -> Date? in
            guard case .reading(let reading) = entry, reading.source == .weather else { return nil }
            return reading.timestamp
        }.max()
        return newest ?? now
    }

    // From `start` rather than now: the risk's hour is that of the newest weather reading, up to
    // three hours old, and the low ahead needs every one of the 24 hours after it, so the hours
    // between it and now come from the forecast's past hours, which its answer holds back to the day
    // before. Through `forecastHorizon` after now all the same, so no hour past a day ahead is read.
    /// The weather source's forecast from the hour holding `start` through ``forecastHorizon`` after
    /// now, at the place the location service last knew, none when it knows no place, or `nil` when
    /// the forecast can't be read or doesn't answer within `forecastTimeout` on the reads' clock; the
    /// request is timed as a stage of the reads' timing, and its failure counted by its error's case.
    ///
    /// - Throws: `CancellationError` alone, when the read was cancelled.
    func forecast(from start: Date) async throws -> [PressureReading]? {
        do {
            guard let place = try await locationService.lastKnownLocation().execute() else {
                Self.forecastLogger.notice("No place is known for the forecast, so the risk is worked out without it")
                return []
            }
            // Built for this call, so the timeout cancels this request alone. Its own TimeoutError, so
            // the stage's failures tell a slow answer from a failed request.
            let forecast = try await timing.measure("Reading the forecast for the risk") {
                try await forecastService.hourlyForecast(at: BarometerService::Coordinate(place), from: start)
                    .timeout(Self.forecastTimeout, clock: clock)
                    .execute()
            }
            return Self.withinHorizon(forecast.readings, of: now)
        } catch {
            // Only a CancellationError counts: the risk runs in a job of the service's queue, which
            // runs to its end whatever its caller does, so the task itself is never cancelled here.
            guard !(error is CancellationError) else {
                Self.forecastLogger.debug("Reading the forecast for the risk was cancelled")
                throw CancellationError()
            }
            // A WeatherHistoryError, payload-free, or Afluent's TimeoutError.
            Self.forecastLogger.notice("Reading the forecast for the risk failed, so it is left out: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

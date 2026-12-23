import Afluent
import BarometerService
import Clocks
import Foundation
import LocationService
import os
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

    /// The weather source's forecast from `now` through ``forecastHorizon`` after it, at the place
    /// `locationService` last knew, none when it knows no place, or `nil` when the forecast can't be
    /// read or doesn't answer within `forecastTimeout` on `clock`.
    ///
    /// - Throws: `CancellationError` alone, when the read was cancelled.
    static func forecast(
        at now: Date,
        locationService: LocationService,
        forecastService: WeatherForecastService,
        clock: AnyClock<Duration>
    ) async throws -> [PressureReading]? {
        do {
            guard let place = try await locationService.lastKnownLocation().execute() else {
                Self.forecastLogger.notice("No place is known for the forecast, so the risk is worked out without it")
                return []
            }
            // Built for this call, so the timeout cancels this request alone.
            let forecast = try await forecastService.hourlyForecast(at: BarometerService::Coordinate(place), from: now)
                .timeout(forecastTimeout, clock: clock, customError: WeatherHistoryError.transportFailed)
                .execute()
            return withinHorizon(forecast.readings, of: now)
        } catch {
            // Only a CancellationError counts: the risk runs in a job of the service's queue, which
            // runs to its end whatever its caller does, so the task itself is never cancelled here.
            guard !(error is CancellationError) else {
                Self.forecastLogger.debug("Reading the forecast for the risk was cancelled")
                throw CancellationError()
            }
            // A WeatherHistoryError, payload-free, or nothing else.
            Self.forecastLogger.notice("Reading the forecast for the risk failed, so it is left out: \(String(describing: error), privacy: .public)")
            return nil
        }
    }
}

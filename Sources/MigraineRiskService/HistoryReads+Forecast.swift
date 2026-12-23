import Afluent
import BarometerService
import Clocks
import Foundation
import LocationService
import os
import WeatherHistory

// Apart from HistoryReads, which holds the reads' cache, as the forecast read is a static function
// of its arguments alone.
extension HistoryReads {
    private static let forecastLogger = Logger(subsystem: "MigraineRiskService", category: "HistoryReads")

    /// How long the forecast is waited for before the risk is worked out without it.
    static let forecastTimeout = Duration.seconds(10)

    /// The weather source's forecast from `now` at the place `locationService` last knew, none when
    /// it knows no place, or `nil` when the forecast can't be read or doesn't answer within
    /// `forecastTimeout` on `clock`.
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
            return try await forecastService.hourlyForecast(at: BarometerService::Coordinate(place), from: now)
                .timeout(forecastTimeout, clock: clock, customError: WeatherHistoryError.transportFailed)
                .execute()
                .readings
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

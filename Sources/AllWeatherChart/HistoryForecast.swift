import Afluent
import AirQualityHistory
import BarometerService
import Clocks
import Foundation
import os
import Telemetry
import WeatherHistory

// Written again rather than shared with the home screen's read (HomeForecast) and the risk's: each is a few lines over the
// same service, and a module for them would couple three that know nothing of each other.
/// Reads the weather source's forecast and the air quality source's for the charts of a period.
package enum HistoryForecast {
    private static let logger = Logger(subsystem: "AllWeatherChart", category: "HistoryForecast")

    /// How long each forecast is waited for before the charts go without it.
    package static let timeout = Duration.seconds(10)

    /// Each read timed as a stage, a span and a duration, on the screen's `clock`; a failure,
    /// a timeout among them, counted by its error's case.
    private static func timing(_ clock: AnyClock<Duration>) -> StageTiming {
        StageTiming(subsystem: "AllWeatherChart", category: "HistoryForecast", clock: clock)
    }

    /// The forecast's readings from `now` at `place`, through `service`; none without a place, when
    /// the forecast can't be read, the read is cancelled, or it doesn't answer within ``timeout`` on
    /// `clock`.
    package static func readings(
        at place: BarometerService::Coordinate?,
        from now: Date,
        service: WeatherForecastService,
        clock: AnyClock<Duration>
    ) async -> [PressureReading] {
        guard let place else {
            logger.debug("No weather reading in the period has a place, so no forecast is read")
            return []
        }
        do {
            // Built for this call, so the timeout cancels this request alone.
            return try await timing(clock).measure("Reading the forecast for History") {
                try await service.hourlyForecast(at: place, from: now)
                    .timeout(timeout, clock: clock)
                    .execute()
                    .readings
            }
        } catch _ where Task.isCancelled {
            // The screen went away or read another period; the service reports a cancelled request
            // as a transport failure, which isn't one.
            logger.debug("Reading the forecast was cancelled")
        } catch is CancellationError {
            logger.debug("Reading the forecast was cancelled")
        } catch is TimeoutError {
            logger.notice("The forecast didn't answer within \(String(describing: timeout), privacy: .public), so the charts go without it")
        } catch let error as WeatherHistoryError {
            // Payload-free, so it names the failure and carries nothing of the person's.
            logger.notice("Reading the forecast failed, so the charts go without it: \(String(describing: error), privacy: .public)")
        } catch {
            // The service throws nothing else, but an error of unknown shape could carry a value.
            logger.notice("Reading the forecast failed, so the charts go without it: \(String(describing: error), privacy: .private)")
        }
        return []
    }

    // Apart from the weather's, each with its own timeout, so a slow or failed air quality read
    // leaves the air quality chart alone without its forecast and the weather's lines as they are.
    /// The air quality forecast's hours from `now` at `place`, through `service`; none without a
    /// place, when the forecast can't be read, the read is cancelled, or it doesn't answer within
    /// ``timeout`` on `clock`; timed as `stage`, or untimed with `nil`, for a read whose span would say
    /// what the person tries.
    package static func airQuality(
        at place: BarometerService::Coordinate?,
        from now: Date,
        service: AirQualityForecastService,
        clock: AnyClock<Duration>,
        stage: StaticString? = "Reading the air quality forecast for History"
    ) async -> [AirQualityReading] {
        guard let place else {
            logger.debug("No weather reading in the period has a place, so no air quality forecast is read")
            return []
        }
        do {
            // Built for this call, so the timeout cancels this request alone.
            let read = service.hourlyAirQualityForecast(at: place, from: now).timeout(timeout, clock: clock)
            guard let stage else { return try await read.execute() }
            return try await timing(clock).measure(stage) { try await read.execute() }
        } catch _ where Task.isCancelled {
            logger.debug("Reading the air quality forecast was cancelled")
        } catch is CancellationError {
            logger.debug("Reading the air quality forecast was cancelled")
        } catch is TimeoutError {
            logger.notice(
                "The air quality forecast didn't answer within \(String(describing: timeout), privacy: .public), so its chart goes without it"
            )
        } catch let error as AirQualityHistoryError {
            // Payload-free, so it names the failure and carries nothing of the person's.
            logger.notice("Reading the air quality forecast failed, so its chart goes without it: \(String(describing: error), privacy: .public)")
        } catch {
            // The service throws nothing else, but an error of unknown shape could carry a value.
            logger.notice("Reading the air quality forecast failed, so its chart goes without it: \(String(describing: error), privacy: .private)")
        }
        return []
    }
}

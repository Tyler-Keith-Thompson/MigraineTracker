import Afluent
import BarometerService
import Clocks
import Foundation
import os
import WeatherHistory

// Written again rather than shared with the home screen's read (HomeForecast) and the risk's: each is a few lines over the
// same service, and a module for them would couple three that know nothing of each other.
/// Reads the weather source's forecast for the history screen's charts.
enum HistoryForecast {
    private static let logger = Logger(subsystem: "HistoryFeature", category: "HistoryForecast")

    /// How long the forecast is waited for before the charts go without it.
    static let timeout = Duration.seconds(10)

    /// The forecast's readings from `now` at `place`, through `service`; none without a place, when
    /// the forecast can't be read, the read is cancelled, or it doesn't answer within ``timeout`` on
    /// `clock`.
    static func readings(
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
            return try await service.hourlyForecast(at: place, from: now)
                .timeout(timeout, clock: clock)
                .execute()
                .readings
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
}

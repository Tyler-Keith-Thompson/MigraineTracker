import Afluent
import BarometerService
import Clocks
import Foundation
import os
import MigraineLog
import PressureTrend
import WeatherHistory

// The forecast is read at the newest weather reading's place, which the fill read it at, rather
// than where the device last was: the outlook measures the forecast from that reading, and a
// forecast of another place would measure a change that isn't there. Rejected: LocationService's
// last known location, which after a move compares two places until the next fill.
// Written again rather than shared with the history screen's read and the risk's: each is a few
// lines over the same service, and a module for them would couple three that know nothing of each
// other.
/// The forecast the home screen shows the day ahead from: none until it is read, or when it can't
/// be, or the forecast read at the place of the weather reading it was read for.
enum HomeForecast: Equatable {
    private static let logger = Logger(subsystem: "HomeFeature", category: "HomeForecast")

    /// None: not read yet, or it couldn't be.
    case none
    /// The forecast read at `place`.
    case read(WeatherForecast, at: BarometerService::Coordinate)

    /// The forecast's day ahead as of a moment: what it says, and the time it was measured at, whose
    /// day the words call today.
    struct DayAhead: Equatable {
        /// What the forecast says over the day ahead.
        let outlook: PressureOutlook
        /// The time now the outlook was measured at.
        let now: Date
    }

    // A forecast read for an earlier reading at the same place still holds until the next read
    // replaces it, so the line stays put while the fill's new reading is read for again. The time
    // now is read from `clock` only once there is a forecast to measure, and once, so the hours left
    // out and the day the words call today agree.
    /// The forecast's day ahead from `latest` as of `clock`'s time now, or `nil` when it has none to
    /// tell: none was read, it was read at another place than `latest`'s, or it doesn't say.
    ///
    /// - Parameters:
    ///   - latest: The newest weather reading, which the change is measured from.
    ///   - clock: The clock the time now is read from: hours before it are past, and its day is today.
    func dayAhead(from latest: PressureReading, clock: WallClock) -> DayAhead? {
        guard case .read(let forecast, let place) = self, latest.location == place else { return nil }
        let now = clock.now
        return PressureOutlook(from: latest, now: now, forecast: forecast.readings).map { DayAhead(outlook: $0, now: now) }
    }

    /// The forecast's readings read at `latest`'s place, or none when none was read there.
    ///
    /// - Parameter latest: The newest weather reading, whose place the forecast must be of.
    func readings(at latest: PressureReading) -> [PressureReading] {
        guard case .read(let forecast, let place) = self, latest.location == place else { return [] }
        return forecast.readings
    }

    /// How long the forecast is waited for before the screen goes without it.
    static let timeout = Duration.seconds(10)

    // A forecast that can't be read shows nothing rather than words about it: the trend and the
    // risk above say what the screen is for, and the next fill tries again.
    /// The forecast at `latest`'s place from its hour, through `service`, or ``none`` when it has no
    /// place, the forecast can't be read, the read is cancelled, or it doesn't answer within
    /// ``timeout`` on `clock`.
    static func reading(for latest: PressureReading, from service: WeatherForecastService, clock: AnyClock<Duration>) async -> HomeForecast {
        guard let place = latest.location else {
            logger.debug("The weather reading has no place, so no forecast is read")
            return .none
        }
        do {
            // Built for this call, so the timeout cancels this request alone.
            let forecast = try await service.hourlyForecast(at: place, from: latest.timestamp)
                .timeout(timeout, clock: clock)
                .execute()
            return .read(forecast, at: place)
        } catch _ where Task.isCancelled {
            // The screen went away or read for a newer reading; the service reports a cancelled
            // request as a transport failure, which isn't one.
            logger.debug("Reading the forecast was cancelled")
        } catch is CancellationError {
            logger.debug("Reading the forecast was cancelled")
        } catch is TimeoutError {
            logger.notice("The forecast didn't answer within \(String(describing: timeout), privacy: .public), so the day ahead isn't shown")
        } catch let error as WeatherHistoryError {
            // Payload-free, so it names the failure and carries nothing of the person's.
            logger.notice("Reading the forecast failed, so the day ahead isn't shown: \(String(describing: error), privacy: .public)")
        } catch {
            // The service throws nothing else, but an error of unknown shape could carry a value.
            logger.notice("Reading the forecast failed, so the day ahead isn't shown: \(String(describing: error), privacy: .private)")
        }
        return .none
    }
}

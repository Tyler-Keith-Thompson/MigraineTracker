import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import RESTServiceContent
import RESTServiceURLSession

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a WeatherHistoryError or, once cancelled, CancellationError.
/// The weather source's forecast at a place, hour by hour for the week ahead: the sea-level
/// pressure, with the rest of each hour's forecast weather. Open-Meteo's forecast API, which draws
/// in the US on NOAA's own models (HRRR and GFS).
///
/// A request carries what a ``WeatherHistoryService`` request does and no more: a location rounded
/// to two decimal places of a degree, English as its language, and the units it wants, over TLS
/// 1.3. It goes over the same transport, `Container.weatherHistoryTransport`.
@Mockable
public protocol WeatherForecastService: Sendable {
    // One moment, the first hour wanted, rather than now and a start beside it: the service reads no
    // clock and keeps nothing by now, so a second date would only be compared with the first. Each
    // caller says where it wants the forecast from: History and Insights now, as they draw and check
    // what is to come; the risk its newest reading, so its hours ahead have no gap.
    /// The forecast at `location` for each hour from the one holding `start` to the end of the
    /// seventh GMT day from today, as work that runs when it is executed.
    ///
    /// Each hour is one reading of the forecast pressure reduced to mean sea level, carrying the
    /// rest of the hour's forecast weather as its ``/BarometerService/PressureReading/conditions``.
    /// The hour holding `start` is kept; the hours before it are left out, as is an hour the source
    /// has no pressure for, and a value of the rest it has none for is `nil`. Each reading's source
    /// is ``/BarometerService/PressureSource/forecast``, its location is `location` as sent, and its
    /// ``/BarometerService/PressureReading/elevation`` the ground's height there as the source gives
    /// it, `nil` when the answer leaves it out or gives something other than a number.
    ///
    /// The answer reaches back to the start of yesterday in GMT, so `start` may be earlier than now:
    /// a caller that wants only what is to come passes the time now, and one that reads the forecast
    /// on from its newest reading passes that reading's time, so the hours since it come from the
    /// forecast too. An hour before the start of yesterday in GMT is never in the answer.
    ///
    /// `start` is fixed when the work is built: executing it again, or later, keeps the hours from
    /// the one that held `start` then. A caller that retries the forecast or runs it later builds new
    /// work with the moment of each run.
    ///
    /// - Parameters:
    ///   - location: Where to read the forecast; its latitude and longitude are rounded to two
    ///     decimal places before they are sent.
    ///   - start: The moment the forecast is wanted from; the hour holding it is the first one kept.
    /// - Returns: Work that yields the forecast, and throws ``WeatherHistoryError/transportFailed``
    ///   when no answer came, ``WeatherHistoryError/rejected`` when the source refused the request,
    ///   ``WeatherHistoryError/unavailable`` when it failed or was too busy to answer it,
    ///   ``WeatherHistoryError/malformedResponse`` when the answer isn't the hourly weather asked
    ///   for, or `CancellationError` when it was cancelled.
    func hourlyForecast(at location: Coordinate, from start: Date) -> any AsynchronousUnitOfWork<WeatherForecast>
}

// Open-Meteo's forecast API, which the history already asks for its last three months, so the
// forecast shares its transport, its query, its decoding and its errors. Rejected: api.weather.gov's
// gridpoint forecasts, which hold no reliable hourly sea-level pressure series, cover the US alone,
// and want a User-Agent naming a contact, which the app can't send without naming the person; and
// NOAA's raw GRIB files (HRRR, GFS), far too heavy to fetch and decode on a phone.
// No retries, for the history's reasons (WeatherHistoryService.swift). No shareFromCache either, as
// the history has none: the one caller asks once per screen.
struct _WeatherForecastService: WeatherForecastService {
    // Computed, so each service resolves the transport in the container it is made in.
    private static var configuration: RESTServiceConfiguration {
        RESTServiceConfiguration(transport: Container.weatherHistoryTransport())
    }

    @ConstructorInjected(Container.RESTService, Self.configuration)
    private var restService: any RESTService

    func hourlyForecast(at location: Coordinate, from start: Date) -> any AsynchronousUnitOfWork<WeatherForecast> {
        let sent = location.coarse
        let firstHour = start.startOfHour
        return restService.get(WeatherHistoryEndpoint.forecast.url.appending(queryItems: Self.query(at: sent))) { try $0.namingEnglish() }
            .decode(type: HourlyWeather.self, decoder: JSONDecoder())
            .tryMap { WeatherForecast(readings: try $0.readings(of: .forecast, at: sent, in: firstHour...)) }
            .mapError(WeatherHistoryError.translating)
    }

    // Seven days, Open-Meteo's default, from the start of today in GMT, and the day before it, so a
    // caller reading on from a reading taken before midnight GMT gets the hours since it. The hours
    // before the one asked from come back too and are left out once read, as a request can't start
    // at an hour. Rejected: past_hours, counted back from the hour the source's own clock is in,
    // which a phone whose clock differs from it could ask for too few of; a day more is 24 hours of
    // a few numbers each.
    /// The query asking for the hourly forecast at `location`, in fixed units, for yesterday, today
    /// and the six GMT days after it.
    private static func query(at location: Coordinate) -> [URLQueryItem] {
        HourlyWeather.query(at: location) + [
            URLQueryItem(name: "forecast_days", value: "7"),
            URLQueryItem(name: "past_days", value: "1")
        ]
    }
}

extension Date {
    /// The start of the hour holding this moment.
    fileprivate var startOfHour: Date {
        Date(timeIntervalSince1970: (timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
    }
}

extension Container {
    // Unique: the service holds only its client, which costs nothing to make.
    /// The weather source's forecast every caller resolves.
    ///
    /// Tests register a `MockWeatherForecastService`, or resolve the real one over a mocked
    /// transport.
    public static let weatherForecastService = Factory { _WeatherForecastService() as WeatherForecastService }
}

import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import RESTServiceContent
import RESTServiceURLSession

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always a WeatherHistoryError or, once cancelled, CancellationError.
/// The weather source's hourly weather at a place: the sea-level pressure, the temperature, the
/// humidity, the dew point, the apparent temperature, the wind and its gusts, the precipitation and
/// the cloud cover. Open-Meteo, which draws in the US on NOAA's own models (HRRR and GFS).
///
/// A request carries only a coarse location, rounded to two decimal places of a degree (about a
/// kilometer), and the days asked for, over TLS 1.3. It names English as its language whatever the
/// person's settings, so nothing else about the person goes with it. It names the units it wants
/// (hectopascals, degrees Celsius, percent, kilometers an hour and millimeters), so every reading
/// comes back in the same ones whatever the source's defaults.
@Mockable
public protocol WeatherHistoryService: Sendable {
    /// The weather at each hour of `interval` at `location`, as work that runs when it is executed.
    ///
    /// The source is asked for every whole GMT day the interval touches, and only the hours at or
    /// after the interval's start and before its end come back. Each hour is one reading of the
    /// pressure reduced to mean sea level, carrying the rest of the hour's weather as its
    /// ``/BarometerService/PressureReading/conditions``. An hour the source has no pressure for is
    /// left out; a value of the rest it has none for is `nil`. Each reading's source is
    /// ``/BarometerService/PressureSource/weather``, its location is `location` as sent, and its
    /// ``/BarometerService/PressureReading/elevation`` the ground's height there as the source gives
    /// it, `nil` when the answer leaves it out or gives something other than a number.
    ///
    /// - Parameters:
    ///   - location: Where to read the weather; its latitude and longitude are rounded to two
    ///     decimal places before they are sent.
    ///   - interval: The hours to read, its end left out. The caller keeps it within the days
    ///     `endpoint` holds, and out of the future, which the source fills with its forecast.
    ///   - endpoint: The API to ask.
    /// - Returns: Work that yields the readings oldest first, and throws
    ///   ``WeatherHistoryError/transportFailed`` when no answer came,
    ///   ``WeatherHistoryError/rejected`` when the source refused the request,
    ///   ``WeatherHistoryError/unavailable`` when it failed or was too busy to answer it,
    ///   ``WeatherHistoryError/malformedResponse`` when the answer isn't the hourly weather asked
    ///   for, or `CancellationError` when it was cancelled.
    func hourlyWeather(
        at location: Coordinate,
        in interval: DateInterval,
        from endpoint: WeatherHistoryEndpoint
    ) -> any AsynchronousUnitOfWork<[PressureReading]>
}

// No retries here: a fill that fails is tried again at its next trigger (HistoryBackfill), which is
// minutes away at most, and Open-Meteo's free tier allows 600 calls a minute, far beyond the app's
// few. Rejected: respondToRateLimiting and retryTransportFailures, which would hold a background
// refresh's short budget on a wait.
struct _WeatherHistoryService: WeatherHistoryService {
    // Computed, so each service resolves the transport in the container it is made in.
    private static var configuration: RESTServiceConfiguration {
        RESTServiceConfiguration(transport: Container.weatherHistoryTransport())
    }

    @ConstructorInjected(Container.RESTService, Self.configuration)
    private var restService: any RESTService

    func hourlyWeather(
        at location: Coordinate,
        in interval: DateInterval,
        from endpoint: WeatherHistoryEndpoint
    ) -> any AsynchronousUnitOfWork<[PressureReading]> {
        let sent = location.coarse
        return restService.get(endpoint.url.appending(queryItems: Self.query(at: sent, in: interval))) { request in
            // URLSession would otherwise send the languages the person reads, which the source
            // doesn't need: its answer is numbers.
            var request = request
            request.headerFields.setValue(try AcceptLanguage("en"))
            return request
        }
            .decode(type: HourlyWeather.self, decoder: JSONDecoder())
            .tryMap { try $0.readings(at: sent, in: interval) }
            .mapError(WeatherHistoryError.translating)
    }

    /// The query asking for the hourly weather at `location`, in fixed units, for every GMT day
    /// `interval` touches.
    private static func query(at location: Coordinate, in interval: DateInterval) -> [URLQueryItem] {
        // The last day is the one holding the interval's last hour, which starts an hour before its
        // end; an interval shorter than an hour holds only its start.
        let lastHour = max(interval.start, interval.end.addingTimeInterval(-3_600))
        return [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", location.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", location.longitude)),
            URLQueryItem(name: "hourly", value: HourlySeries.requestedVariables),
            URLQueryItem(name: "temperature_unit", value: "celsius"),
            URLQueryItem(name: "wind_speed_unit", value: "kmh"),
            URLQueryItem(name: "precipitation_unit", value: "mm"),
            URLQueryItem(name: "timezone", value: "GMT"),
            URLQueryItem(name: "start_date", value: interval.start.formatted(Self.day)),
            URLQueryItem(name: "end_date", value: lastHour.formatted(Self.day))
        ]
    }

    /// A GMT date as Open-Meteo reads one: "2026-12-14".
    private static let day = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
}

extension Coordinate {
    // The location service rounds already; rounded again here so that nothing finer ever leaves the
    // device, whoever made the coordinate.
    /// The point rounded to two decimal places of a degree, halves away from zero.
    fileprivate var coarse: Coordinate {
        Coordinate(latitude: (latitude * 100).rounded() / 100, longitude: (longitude * 100).rounded() / 100)
    }
}

extension WeatherHistoryError {
    // Conditions rather than a switch's case patterns, so `just mutate` can plant a bug in each.
    // mapError hands a CancellationError on without calling this.
    /// The error the service throws for `error`: the weather history error it means, or `error`
    /// itself when it is one already.
    @Sendable
    fileprivate static func translating(_ error: any Error) -> any Error {
        if error is WeatherHistoryError {
            return error
        }
        if let refusal = error as? HTTPClientError {
            // Too many requests is the source too busy for now, not this request refused.
            return refusal == .tooManyRequests ? WeatherHistoryError.unavailable : WeatherHistoryError.rejected
        }
        if error is HTTPServerError {
            return WeatherHistoryError.unavailable
        }
        // decode wraps a DecodingError in ContentDecodingError.decodingFailed.
        if error is ContentDecodingError {
            return WeatherHistoryError.malformedResponse
        }
        // RESTServiceError's transportFailed, invalidRequest and notHTTPResponse alike: nothing
        // usable came back.
        return WeatherHistoryError.transportFailed
    }
}

extension Container {
    // Cached: one URLSession, so every request shares its connection pool. Ephemeral, so nothing is
    // cached or kept on disk, and TLS 1.3 at least, as App Transport Security requires of the
    // source's hosts too. A request gives up after 30 seconds without a byte, and after 60 in all,
    // so an answer that trickles in can't hold a fill, and every fill sharing it, for ever.
    /// The transport requests to the weather source go over; tests register a
    /// `MockRESTServiceTransport`.
    package static let weatherHistoryTransport = Factory(scope: .cached) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv13
        return Container.RESTServiceURLSessionTransport()(URLSession(configuration: configuration))
    }

    // Unique: the service holds only its client, which costs nothing to make.
    /// The weather source every caller resolves.
    ///
    /// Tests register a `MockWeatherHistoryService`, or resolve the real one over a mocked
    /// transport.
    public static let weatherHistoryService = Factory { _WeatherHistoryService() as WeatherHistoryService }
}

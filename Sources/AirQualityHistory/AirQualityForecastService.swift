import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import RESTServiceContent
import RESTServiceURLSession

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always an AirQualityHistoryError or, once cancelled, CancellationError.
/// The air quality source's forecast at a place, hour by hour for the days ahead: the same air an
/// ``AirQualityHistoryService`` reads for the past. Open-Meteo's air quality API, which forecasts
/// from the CAMS models.
///
/// A request carries what an ``AirQualityHistoryService`` request does and no more: a location
/// rounded to two decimal places of a degree and English as its language, over TLS 1.3. It goes over
/// the same transport, `Container.airQualityHistoryTransport`.
@Mockable
public protocol AirQualityForecastService: Sendable {
    /// The forecast air at `location` for each hour from the one holding `now` to the end of the
    /// fifth GMT day from today, as work that runs when it is executed.
    ///
    /// Each hour is one reading, oldest first. The hour in progress at `now` is kept and the hours
    /// before it are left out; a value the source has none for at an hour is `nil`, and the hour
    /// still comes back, as the history's do (``AirQualityHistoryService``), with the same checks of
    /// the answer.
    ///
    /// `now` is fixed when the work is built: executing it again, or later, keeps the hours from the
    /// one that held `now` then.
    ///
    /// - Parameters:
    ///   - location: Where to read the forecast; its latitude and longitude are rounded to two
    ///     decimal places before they are sent.
    ///   - now: The moment the forecast is for; the hour holding it is the first one kept.
    /// - Returns: Work that yields the readings oldest first, and throws
    ///   ``AirQualityHistoryError/transportFailed`` when no answer came,
    ///   ``AirQualityHistoryError/rejected`` when the source refused the request,
    ///   ``AirQualityHistoryError/unavailable`` when it failed or was too busy to answer it,
    ///   ``AirQualityHistoryError/malformedResponse`` when the answer isn't the hourly air quality
    ///   asked for, or `CancellationError` when it was cancelled.
    func hourlyAirQualityForecast(at location: Coordinate, from now: Date) -> any AsynchronousUnitOfWork<[AirQualityReading]>
}

// The history's API, transport, decoding and errors, so the forecast's answer is checked as the
// history's is. Five days, Open-Meteo's default for the air quality forecast and as far as the CAMS
// global model reaches; the screen shows three at most. No retries, for the history's reasons.
struct _AirQualityForecastService: AirQualityForecastService {
    // Computed, so each service resolves the transport in the container it is made in.
    private static var configuration: RESTServiceConfiguration {
        RESTServiceConfiguration(transport: Container.airQualityHistoryTransport())
    }

    @ConstructorInjected(Container.RESTService, Self.configuration)
    private var restService: any RESTService

    func hourlyAirQualityForecast(at location: Coordinate, from now: Date) -> any AsynchronousUnitOfWork<[AirQualityReading]> {
        let kept = DateInterval(start: now.startOfHour, end: .distantFuture)
        return restService.get(_AirQualityHistoryService.endpoint.appending(queryItems: Self.query(at: location.coarse))) {
            try $0.namingEnglish()
        }
        .decode(type: HourlyAirQuality.self, decoder: JSONDecoder())
        .tryMap { try $0.readings(in: kept) }
        .mapError(AirQualityHistoryError.translating)
    }

    // From the start of today in GMT: the past hours of today come back too, and are left out once
    // read, as a request can't start at an hour.
    /// The query asking for the hourly air at `location` for today and the four GMT days after it.
    private static func query(at location: Coordinate) -> [URLQueryItem] {
        [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", location.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", location.longitude)),
            URLQueryItem(name: "hourly", value: AirQualitySeries.requestedVariables),
            URLQueryItem(name: "timezone", value: "GMT"),
            URLQueryItem(name: "forecast_days", value: "5")
        ]
    }
}

extension Date {
    // Written again rather than shared with WeatherHistory, which counts hours alike: the two
    // services know nothing of each other, and the line is one.
    /// The start of the GMT hour holding this moment.
    fileprivate var startOfHour: Date {
        Date(timeIntervalSince1970: (timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
    }
}

extension Container {
    // Unique: the service holds only its client, which costs nothing to make.
    /// The air quality source's forecast every caller resolves.
    ///
    /// Tests register a `MockAirQualityForecastService`, or resolve the real one over a mocked
    /// transport.
    public static let airQualityForecastService = Factory { _AirQualityForecastService() as AirQualityForecastService }
}

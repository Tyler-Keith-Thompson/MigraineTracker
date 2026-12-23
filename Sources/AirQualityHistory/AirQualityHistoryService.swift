import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Mockable
import RESTServiceContent
import RESTServiceURLSession
import URLMacro

// The work throws `any Error` because Afluent's units of work aren't typed (AFLU-104); what it
// throws is always an AirQualityHistoryError or, once cancelled, CancellationError.
/// The air quality source's hourly air at a place: particulate matter (PM2.5 and PM10), ozone,
/// nitrogen dioxide, the US Air Quality Index and, where it is modelled, the pollen of alder,
/// birch, grass, mugwort, olive and ragweed. Open-Meteo's air quality API, which draws on the CAMS
/// European and global air quality forecasts; its pollen is modelled for Europe alone.
///
/// A request carries only a coarse location, rounded to two decimal places of a degree (about a
/// kilometer), and the days asked for, over TLS 1.3. It names English as its language whatever the
/// person's settings, so nothing else about the person goes with it. The source takes no units, so
/// the units of the answer are checked against its own: micrograms per cubic meter for the
/// pollutants and grains per cubic meter for the pollen.
@Mockable
public protocol AirQualityHistoryService: Sendable {
    /// The air at each hour of `interval` at `location`, as work that runs when it is executed.
    ///
    /// The source is asked for every whole GMT day the interval touches, and only the hours at or
    /// after the interval's start and before its end come back, one reading each, oldest first; an
    /// answer giving an hour twice is malformed. A
    /// value the source has none for at an hour is `nil`, and the hour still comes back, with every
    /// value `nil` when it has none at all.
    ///
    /// - Parameters:
    ///   - location: Where to read the air; its latitude and longitude are rounded to two decimal
    ///     places before they are sent.
    ///   - interval: The hours to read, its end left out. The caller keeps it within the last 92
    ///     days, which the source holds, and out of the future, which it fills with its forecast.
    /// - Returns: Work that yields the readings oldest first, and throws
    ///   ``AirQualityHistoryError/transportFailed`` when no answer came,
    ///   ``AirQualityHistoryError/rejected`` when the source refused the request,
    ///   ``AirQualityHistoryError/unavailable`` when it failed or was too busy to answer it,
    ///   ``AirQualityHistoryError/malformedResponse`` when the answer isn't the hourly air quality
    ///   asked for, or `CancellationError` when it was cancelled.
    func hourlyAirQuality(at location: Coordinate, in interval: DateInterval) -> any AsynchronousUnitOfWork<[AirQualityReading]>
}

// No retries here, as for the weather: a fill whose air quality fails is tried again at its next
// trigger (HistoryBackfill), minutes away at most, and Open-Meteo's free tier allows 600 calls a
// minute. Rejected: respondToRateLimiting and retryTransportFailures, which would hold a background
// refresh's short budget on a wait.
struct _AirQualityHistoryService: AirQualityHistoryService {
    // Computed, so each service resolves the transport in the container it is made in.
    private static var configuration: RESTServiceConfiguration {
        RESTServiceConfiguration(transport: Container.airQualityHistoryTransport())
    }

    @ConstructorInjected(Container.RESTService, Self.configuration)
    private var restService: any RESTService

    func hourlyAirQuality(at location: Coordinate, in interval: DateInterval) -> any AsynchronousUnitOfWork<[AirQualityReading]> {
        restService.get(Self.endpoint.appending(queryItems: Self.query(at: location.coarse, in: interval))) { try $0.namingEnglish() }
            .decode(type: HourlyAirQuality.self, decoder: JSONDecoder())
            .tryMap { try $0.readings(in: interval) }
            .mapError(AirQualityHistoryError.translating)
    }

    /// The URL requests go to, before their query; the forecast's go there too.
    static let endpoint = #URL("https://air-quality-api.open-meteo.com/v1/air-quality")

    /// The query asking for the hourly air at `location` for every GMT day `interval` touches.
    private static func query(at location: Coordinate, in interval: DateInterval) -> [URLQueryItem] {
        // The last day is the one holding the interval's last hour, which starts an hour before its
        // end; an interval shorter than an hour holds only its start.
        let lastHour = max(interval.start, interval.end.addingTimeInterval(-3_600))
        return [
            URLQueryItem(name: "latitude", value: String(format: "%.2f", location.latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.2f", location.longitude)),
            URLQueryItem(name: "hourly", value: AirQualitySeries.requestedVariables),
            URLQueryItem(name: "timezone", value: "GMT"),
            URLQueryItem(name: "start_date", value: interval.start.formatted(Self.day)),
            URLQueryItem(name: "end_date", value: lastHour.formatted(Self.day))
        ]
    }

    /// A GMT date as Open-Meteo reads one: "2026-12-14".
    private static let day = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
}

extension HTTPRequest {
    // URLSession would otherwise send the languages the person reads, which the source doesn't
    // need: its answer is numbers.
    /// The same request, naming English as the one language it reads.
    ///
    /// - Throws: Never in practice: "en" is a well-formed language range.
    func namingEnglish() throws -> HTTPRequest {
        var request = self
        request.headerFields.setValue(try AcceptLanguage("en"))
        return request
    }
}

extension Coordinate {
    // Written again rather than shared with WeatherHistory, which rounds alike: the two services know
    // nothing of each other, and the line is one. The location service rounds already; rounded again
    // here so that nothing finer ever leaves the device, whoever made the coordinate.
    /// The point rounded to two decimal places of a degree, halves away from zero.
    var coarse: Coordinate {
        Coordinate(latitude: (latitude * 100).rounded() / 100, longitude: (longitude * 100).rounded() / 100)
    }
}

extension AirQualityHistoryError {
    // Conditions rather than a switch's case patterns, so `just mutate` can plant a bug in each.
    // mapError hands a CancellationError on without calling this.
    /// The error the service throws for `error`: the air quality history error it means, or `error`
    /// itself when it is one already.
    @Sendable
    static func translating(_ error: any Error) -> any Error {
        if error is AirQualityHistoryError {
            return error
        }
        if let refusal = error as? HTTPClientError {
            // Too many requests is the source too busy for now, not this request refused.
            return refusal == .tooManyRequests ? AirQualityHistoryError.unavailable : AirQualityHistoryError.rejected
        }
        if error is HTTPServerError {
            return AirQualityHistoryError.unavailable
        }
        // decode wraps a DecodingError in ContentDecodingError.decodingFailed.
        if error is ContentDecodingError {
            return AirQualityHistoryError.malformedResponse
        }
        // RESTServiceError's transportFailed, invalidRequest and notHTTPResponse alike: nothing
        // usable came back.
        return AirQualityHistoryError.transportFailed
    }
}

extension Container {
    // Cached: one URLSession, so every request shares its connection pool. Its own rather than the
    // weather's, as each service owns its transport. Ephemeral, so nothing is cached or kept on
    // disk, and TLS 1.3 at least, as App Transport Security requires of the source's hosts too. A
    // request gives up after 30 seconds without a byte, and after 60 in all, so an answer that
    // trickles in can't hold a fill, and every fill sharing it, for ever.
    /// The transport requests to the air quality source go over; tests register a
    /// `MockRESTServiceTransport`.
    package static let airQualityHistoryTransport = Factory(scope: .cached) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 60
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv13
        return Container.RESTServiceURLSessionTransport()(URLSession(configuration: configuration))
    }

    // Unique: the service holds only its client, which costs nothing to make.
    /// The air quality source every caller resolves.
    ///
    /// Tests register a `MockAirQualityHistoryService`, or resolve the real one over a mocked
    /// transport.
    public static let airQualityHistoryService = Factory { _AirQualityHistoryService() as AirQualityHistoryService }
}

import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Generators
import Logging
import Mockable
import MigraineTrackerTestSupport
import PropertyBased
import RESTServiceURLSession
import Sampling
import Testing
import URLMacro
import WeatherHistory

@Suite(.timeLimit(.minutes(1)))
struct WeatherForecastPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Draws are append-only: a new field draws last. An answer of up to
    // seven days, each value missing one time in five and otherwise a tenth, as the source writes
    // them, and a moment from a day before its first hour to a day after its last, to the second,
    // read through the real service over a mocked transport.
    @Test("The forecast is each hour from the one holding its start with a pressure, carrying every value of the hour", .tags(.randomized))
    func theForecastMatchesANaiveWalkOfTheSeries() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = 1_797_465_600
            let hours = generator.integer(in: 0 ... 168)
            let names = [
                "pressure_msl", "temperature_2m", "relative_humidity_2m", "dew_point_2m", "apparent_temperature",
                "precipitation", "cloud_cover", "wind_speed_10m", "wind_gusts_10m"
            ]
            var series: [String: [Double?]] = [:]
            for name in names {
                series[name] = (0 ..< hours).map { _ in
                    generator.bernoulli(0.2) ? nil : Double(generator.integer(in: -400 ... 11_000)) / 10
                }
            }
            let now = midnight + generator.integer(in: -86_400 ... (hours + 24) * 3_600)
            let location = Coordinate(latitude: 39.74, longitude: -104.99)
            let times = (0 ..< hours).map { midnight + $0 * 3_600 }
            // "2026-12-17T15:00:00" without its seconds, as the source writes an hour.
            let time = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day().dateTimeSeparator(.standard)
                .time(includingFractionalSeconds: false)
            var hourly: [String: Any] = ["time": times.map { String(Date(timeIntervalSince1970: Double($0)).formatted(time).dropLast(3)) }]
            for name in names {
                hourly[name] = series[name, default: []].map { $0.map { $0 as Any } ?? NSNull() }
            }
            let units = [
                "time": "iso8601", "pressure_msl": "hPa", "temperature_2m": "°C", "relative_humidity_2m": "%", "dew_point_2m": "°C",
                "apparent_temperature": "°C", "precipitation": "mm", "cloud_cover": "%", "wind_speed_10m": "km/h",
                "wind_gusts_10m": "km/h"
            ]
            func value(_ name: String, _ index: Int) -> Double? {
                series[name, default: []][index]
            }
            // The reference walks the hours and keeps one whose start is at most an hour before now
            // and not after it, or after now, by integer seconds.
            let expected = WeatherForecast(readings: (0 ..< hours).compactMap { index -> PressureReading? in
                guard let pressure = value("pressure_msl", index), times[index] > now - 3_600 else {
                    return nil
                }
                return PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: Double(times[index])),
                    source: .forecast,
                    location: location,
                    conditions: WeatherConditions(
                        temperature: value("temperature_2m", index).map { Measurement(value: $0, unit: .celsius) },
                        relativeHumidity: value("relative_humidity_2m", index),
                        dewPoint: value("dew_point_2m", index).map { Measurement(value: $0, unit: .celsius) },
                        apparentTemperature: value("apparent_temperature", index).map { Measurement(value: $0, unit: .celsius) },
                        windSpeed: value("wind_speed_10m", index).map { Measurement(value: $0, unit: .kilometersPerHour) },
                        windGusts: value("wind_gusts_10m", index).map { Measurement(value: $0, unit: .kilometersPerHour) },
                        precipitation: value("precipitation", index).map { Measurement(value: $0, unit: .millimeters) },
                        cloudCover: value("cloud_cover", index)
                    ),
                    elevation: Measurement(value: 1_597, unit: .meters)
                )
            })
            var actual: WeatherForecast?
            await withTestContainer {
                let answer: [String: Any] = ["hourly_units": units, "hourly": hourly, "elevation": 1_597.0]
                let body = try? JSONSerialization.data(withJSONObject: answer)
                let transport = MockRESTServiceTransport()
                given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                    data: body ?? Data(),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://api.open-meteo.com/v1/forecast")
                ))
                Container.weatherHistoryTransport.register { transport }
                Container.RESTService.useProduction()
                Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
                Container.weatherForecastService.useProduction()
                let sut = Container.weatherForecastService()

                actual = try? await sut.hourlyForecast(at: location, from: Date(timeIntervalSince1970: Double(now))).execute()
            }

            #expect(actual == expected, "seed \(seed)")
        }
    }
}

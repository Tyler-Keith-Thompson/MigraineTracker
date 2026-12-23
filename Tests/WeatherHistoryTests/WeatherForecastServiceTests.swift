import Afluent
import BarometerService
import DependencyInjection
import Foundation
import Logging
import Mockable
import RESTServiceURLSession
import Testing
import URLMacro
import WeatherHistory

// The real forecast service and client over a mocked transport, answering with the forecast made
// by hand in Fixtures/forecast-ahead-2026-12-17.json (see its README): six hours from
// 2026-12-17T00:00Z, 1_797_465_600, the pressure at 03:00 missing.
@Suite(.timeLimit(.minutes(1)))
struct WeatherForecastServiceTests {
    // Asked at 02:30, so 00:00 and 01:00 have passed, 02:00 is in progress and kept, and 03:00 has
    // no pressure.
    @Test func theForecastIsOneReadingAnHourFromTheOneHoldingNowMarkedAsTheForecastAtTheLocationSent() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-ahead-2026-12-17", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_465_600)
            let now = midnight.addingTimeInterval(2.5 * 3_600)
            let location = Coordinate(latitude: 39.74, longitude: -104.99)
            let expected = WeatherForecast(readings: [
                PressureReading(
                    pressure: Measurement(value: 1_019.8, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(2 * 3_600),
                    source: .forecast,
                    location: location,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: -4, unit: .celsius),
                        relativeHumidity: 54,
                        dewPoint: Measurement(value: -12.1, unit: .celsius),
                        apparentTemperature: Measurement(value: -8.6, unit: .celsius),
                        windSpeed: Measurement(value: 6.1, unit: .kilometersPerHour),
                        windGusts: Measurement(value: 11.9, unit: .kilometersPerHour),
                        precipitation: Measurement(value: 0, unit: .millimeters),
                        cloudCover: 35
                    ),
                    elevation: Measurement(value: 1_597, unit: .meters)
                ),
                PressureReading(
                    pressure: Measurement(value: 1_017.6, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(4 * 3_600),
                    source: .forecast,
                    location: location,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: -4.5, unit: .celsius),
                        relativeHumidity: 58,
                        dewPoint: Measurement(value: -11.8, unit: .celsius),
                        apparentTemperature: Measurement(value: -9.3, unit: .celsius),
                        windSpeed: Measurement(value: 6.5, unit: .kilometersPerHour),
                        windGusts: Measurement(value: 13.7, unit: .kilometersPerHour),
                        precipitation: Measurement(value: 0.1, unit: .millimeters),
                        cloudCover: 88
                    ),
                    elevation: Measurement(value: 1_597, unit: .meters)
                ),
                PressureReading(
                    pressure: Measurement(value: 1_016.2, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(5 * 3_600),
                    source: .forecast,
                    location: location,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: -4.4, unit: .celsius),
                        relativeHumidity: 57,
                        dewPoint: Measurement(value: -11.9, unit: .celsius),
                        apparentTemperature: Measurement(value: -9.1, unit: .celsius),
                        windSpeed: Measurement(value: 8.3, unit: .kilometersPerHour),
                        windGusts: Measurement(value: 17.3, unit: .kilometersPerHour),
                        precipitation: Measurement(value: 0.3, unit: .millimeters),
                        cloudCover: 100
                    ),
                    elevation: Measurement(value: 1_597, unit: .meters)
                )
            ])
            let sut = Container.weatherForecastService()

            let actual = try await sut.hourlyForecast(at: location, from: now).execute()

            #expect(actual == expected)
        }
    }

    @Test func aForecastRequestAsksTheForecastAPIForEveryVariableInFixedUnitsInGMTForSevenDaysAndTheDayBefore() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-ahead-2026-12-17", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let expectedPath = "/v1/forecast?latitude=39.74&longitude=-104.99"
                + "&hourly=pressure_msl,temperature_2m,relative_humidity_2m,dew_point_2m,apparent_temperature,"
                + "precipitation,cloud_cover,wind_speed_10m,wind_gusts_10m"
                + "&temperature_unit=celsius&wind_speed_unit=kmh&precipitation_unit=mm"
                + "&timezone=GMT&forecast_days=7&past_days=1"
            let sut = Container.weatherForecastService()

            _ = try await sut.hourlyForecast(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                from: Date(timeIntervalSince1970: 1_797_465_600)
            ).execute()

            verify(transport)
                .send(
                    .matching { $0.method == .get && $0.scheme == "https" && $0.authority == "api.open-meteo.com" && $0.path == expectedPath },
                    body: .value(nil)
                )
                .called(.once)
        }
    }

    @Test func aForecastRequestNamesEnglishAsItsLanguageWhateverThePersonReads() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-ahead-2026-12-17", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let expected = "en"
            let sut = Container.weatherForecastService()

            _ = try await sut.hourlyForecast(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                from: Date(timeIntervalSince1970: 1_797_465_600)
            ).execute()

            verify(transport).send(.matching { $0.headerFields[.acceptLanguage] == expected }, body: .value(nil)).called(.once)
        }
    }

    @Test func theForecastsCoordinatesAreRoundedToTwoDecimalPlacesBeforeTheyAreSentAndTheReadingsCarryThem() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-ahead-2026-12-17", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            // 05:00, the last hour.
            let now = Date(timeIntervalSince1970: 1_797_465_600 + 5 * 3_600)
            let expectedLocation = Coordinate(latitude: 39.75, longitude: -104.99)
            let expectedQuery = "latitude=39.75&longitude=-104.99&"
            let sut = Container.weatherForecastService()

            let actual = try await sut.hourlyForecast(at: Coordinate(latitude: 39.745_1, longitude: -104.985_1), from: now).execute()

            #expect(actual.readings.map(\.location) == [expectedLocation])
            verify(transport).send(.matching { $0.path?.contains(expectedQuery) == true }, body: .any).called(.once)
        }
    }

    // Seconds after 2026-12-17T00:00Z, and the hours (since then) of the readings that come back:
    // the hour holding the start and every one after it with a pressure, 03:00 never.
    @Test(arguments: [
        (-3_600.0, [0, 1, 2, 4, 5]),
        (-1, [0, 1, 2, 4, 5]),
        (0, [0, 1, 2, 4, 5]),
        (7_199, [1, 2, 4, 5]),
        (7_200, [2, 4, 5]),
        (10_799, [2, 4, 5]),
        (10_800, [4, 5]),
        (18_000, [5]),
        (21_599, [5]),
        (21_600, []),
        (7 * 86_400, [])
    ] as [(Double, [Int])])
    func theForecastKeepsTheHourHoldingItsStartAndEveryHourAfterIt(secondsAfterMidnight: Double, expectedHours: [Int]) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-ahead-2026-12-17", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_465_600)
            let expected = expectedHours.map { midnight.addingTimeInterval(Double($0) * 3_600) }
            let sut = Container.weatherForecastService()

            let actual = try await sut.hourlyForecast(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                from: midnight.addingTimeInterval(secondsAfterMidnight)
            ).execute()

            #expect(actual.readings.map(\.timestamp) == expected)
        }
    }

    // The answer to past_days=1 reaches back over midnight GMT: asked from 22:40 on 2026-12-16, the
    // hours from 22:00 come back, across the day's end, and 21:00 doesn't.
    @Test func aStartBeforeMidnightGMTKeepsTheHoursOfTheDayBeforeFromTheOneHoldingIt() async throws {
        try await withTestContainer {
            let fixture = try #require(
                Bundle.module.url(forResource: "forecast-past-day-2026-12-17", withExtension: "json", subdirectory: "Fixtures")
            )
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_465_600)
            let start = midnight.addingTimeInterval(-80 * 60)
            let expectedHours = [-2, -1, 0, 1, 2].map { midnight.addingTimeInterval(Double($0) * 3_600) }
            let expectedPressures = [1_022.6, 1_022.1, 1_021.4, 1_020.9, 1_019.8]
            let sut = Container.weatherForecastService()

            let actual = try await sut.hourlyForecast(at: Coordinate(latitude: 39.74, longitude: -104.99), from: start).execute()

            #expect(actual.readings.map(\.timestamp) == expectedHours)
            #expect(actual.readings.map { $0.pressure.converted(to: .hectopascals).value } == expectedPressures)
            #expect(actual.readings.allSatisfy { $0.source == .forecast })
        }
    }

    // The latest moment a Date holds, far past the year 4001 Date.distantFuture names: no hour
    // comes back, and nothing traps.
    @Test func aMomentPastEveryHourOfTheForecastGivesNoReadings() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-ahead-2026-12-17", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let now = Date(timeIntervalSince1970: 1e15)
            let expected = WeatherForecast(readings: [])
            let sut = Container.weatherForecastService()

            let actual = try await sut.hourlyForecast(at: Coordinate(latitude: 39.74, longitude: -104.99), from: now).execute()

            #expect(actual == expected)
        }
    }

    @Test(arguments: [TransportFailure.notSent, .timedOut, .connectionLost, .other])
    func aForecastRequestThatGetsNoAnswerThrowsTransportFailed(failure: TransportFailure) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willThrow(failure)
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let sut = Container.weatherForecastService()

            func execute() async throws {
                _ = try await sut.hourlyForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_465_600)
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.transportFailed) { try await execute() }
        }
    }

    @Test(arguments: [HTTPResponse.Status.badRequest, .notFound])
    func aForecastRequestTheSourceRefusesThrowsRejected(status: HTTPResponse.Status) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(#"{"error":true,"reason":"Latitude must be in range of -90 to 90°. Given: 91.0."}"#.utf8),
                response: HTTPResponse(status: status, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let sut = Container.weatherForecastService()

            func execute() async throws {
                _ = try await sut.hourlyForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_465_600)
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.rejected) { try await execute() }
        }
    }

    @Test(arguments: [HTTPResponse.Status.tooManyRequests, .internalServerError, .badGateway, .serviceUnavailable])
    func aForecastRequestTheSourceFailsOrIsTooBusyForThrowsUnavailable(status: HTTPResponse.Status) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data("Service Unavailable".utf8),
                response: HTTPResponse(status: status, headerFields: [.contentType: "text/plain"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let sut = Container.weatherForecastService()

            func execute() async throws {
                _ = try await sut.hourlyForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_465_600)
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.unavailable) { try await execute() }
        }
    }

    @Test(arguments: [
        "not JSON",
        "{}",
        #"{"hourly":{"time":["2026-12-17T00:00"]}}"#,
        #"{"hourly":{"time":["2026-12-17T00:00","2026-12-17T01:00"],"pressure_msl":[1021.4]},"hourly_units":{"pressure_msl":"hPa"}}"#,
        #"{"hourly":{"time":["2026-12-17 00:00"],"pressure_msl":[1021.4]},"hourly_units":{"pressure_msl":"hPa"}}"#,
        #"{"hourly":{"time":["2026-12-17T00:00"],"pressure_msl":["high"]},"hourly_units":{"pressure_msl":"hPa"}}"#
    ])
    func aForecastAnswerThatIsNotHourlyWeatherThrowsMalformedResponse(body: String) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(body.utf8),
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let sut = Container.weatherForecastService()

            func execute() async throws {
                _ = try await sut.hourlyForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_465_600)
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    @Test(arguments: [HTTPResponse.Status.ok, .noContent])
    func aForecastAnswerWithNoBodyThrowsMalformedResponse(status: HTTPResponse.Status) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(),
                response: HTTPResponse(status: status, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let sut = Container.weatherForecastService()

            func execute() async throws {
                _ = try await sut.hourlyForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_465_600)
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    // The hand-made answer saying one series is in another unit than the request named; its
    // numbers would be read as though they were in the one it named.
    @Test(arguments: [
        ("pressure_msl", "inHg"), ("temperature_2m", "°F"), ("relative_humidity_2m", "fraction"), ("dew_point_2m", "°F"),
        ("apparent_temperature", "°F"), ("precipitation", "inch"), ("cloud_cover", "fraction"), ("wind_speed_10m", "mp/h"),
        ("wind_gusts_10m", "m/s")
    ])
    func aForecastAnswerInAnotherUnitThanTheRequestNamedThrowsMalformedResponse(series: String, unit: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-ahead-2026-12-17", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            var units = try #require(answer["hourly_units"] as? [String: Any])
            units[series] = unit
            answer["hourly_units"] = units
            let body = try JSONSerialization.data(withJSONObject: answer)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let sut = Container.weatherForecastService()

            func execute() async throws {
                _ = try await sut.hourlyForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_465_600)
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    // The hand-made answer without the pressure's series, or without its unit: the one series
    // every reading needs.
    @Test(arguments: ["hourly", "hourly_units"])
    func aForecastAnswerMissingThePressureOrItsUnitThrowsMalformedResponse(part: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-ahead-2026-12-17", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            var section = try #require(answer[part] as? [String: Any])
            section["pressure_msl"] = nil
            answer[part] = section
            let body = try JSONSerialization.data(withJSONObject: answer)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let sut = Container.weatherForecastService()

            func execute() async throws {
                _ = try await sut.hourlyForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_465_600)
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    @Test func aForecastAnswerThatIsNotJSONByItsContentTypeThrowsMalformedResponse() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-ahead-2026-12-17", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "text/html"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let sut = Container.weatherForecastService()

            func execute() async throws {
                _ = try await sut.hourlyForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_465_600)
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    // A mocked client, whose request waits on a gate nothing opens until it is cancelled.
    @Test func aForecastRequestCancelledBeforeItsAnswerThrowsCancellationError() async throws {
        try await withTestContainer {
            let sent = SingleValueSubject<Void>()
            let answered = SingleValueSubject<RESTServiceResponse>()
            let client = MockRESTService()
            given(client).request(.any, method: .any, body: .any, requestModifier: .any).willProduce { _, _, _, _ in
                DeferredTask {
                    try? sent.send()
                    return try await answered.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.RESTService.register { _ in client }
            Container.weatherHistoryTransport.register { MockRESTServiceTransport() }
            Container.weatherForecastService.useProduction()
            let sut = Container.weatherForecastService()
            let work = sut.hourlyForecast(at: Coordinate(latitude: 39.74, longitude: -104.99), from: Date(timeIntervalSince1970: 1_797_465_600))
            let request = Task { try await work.execute() }
            try await sent.execute()

            request.cancel()

            await #expect(throws: CancellationError.self) { try await request.value }
        }
    }

    // Nothing is sent until the work runs, so a caller can compose it first: of two units of work
    // built for two places, only the one executed reaches the transport, once.
    @Test func nothingIsSentUntilTheForecastsWorkIsExecuted() async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willThrow(TransportFailure.notSent)
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherForecastService.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_465_600)
            let builtQuery = "latitude=40.01&longitude=-105.27&"
            let executedQuery = "latitude=39.74&longitude=-104.99&"
            let sut = Container.weatherForecastService()
            _ = sut.hourlyForecast(at: Coordinate(latitude: 40.01, longitude: -105.27), from: now)
            let executed = sut.hourlyForecast(at: Coordinate(latitude: 39.74, longitude: -104.99), from: now)

            func execute() async throws {
                _ = try await executed.execute()
            }

            await #expect(throws: WeatherHistoryError.transportFailed) { try await execute() }
            verify(transport).send(.any, body: .any).called(.once)
            verify(transport).send(.matching { $0.path?.contains(executedQuery) == true }, body: .any).called(.once)
            verify(transport).send(.matching { $0.path?.contains(builtQuery) == true }, body: .any).called(.never)
        }
    }
}

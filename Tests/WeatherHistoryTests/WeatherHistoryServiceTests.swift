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

// The real service and client over a mocked transport, answering with Open-Meteo's answers recorded
// in Fixtures/ (see its README). 1_797_206_400 is 2026-12-14T00:00Z.
@Suite(.timeLimit(.minutes(1)))
struct WeatherHistoryServiceTests {
    @Test func theForecastsAnswerIsOneReadingAnHourWithItsWeatherMarkedAsTheWeatherSourcesAtTheLocationSent() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.weatherHistoryService.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_206_400)
            let location = Coordinate(latitude: 39.74, longitude: -104.99)
            let expectedCount = 48
            let expectedFirst = PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: start,
                source: .weather,
                location: location,
                conditions: WeatherConditions(
                    temperature: Measurement(value: -0.5, unit: .celsius),
                    relativeHumidity: 21,
                    dewPoint: Measurement(value: -20.2, unit: .celsius),
                    apparentTemperature: Measurement(value: -4.8, unit: .celsius),
                    windSpeed: Measurement(value: 3.6, unit: .kilometersPerHour),
                    windGusts: Measurement(value: 38.9, unit: .kilometersPerHour),
                    precipitation: Measurement(value: 0, unit: .millimeters),
                    cloudCover: 5
                ),
                // The fixture's answer gives the ground's height at the place.
                elevation: Measurement(value: 1_597, unit: .meters)
            )
            let expectedLast = PressureReading(
                pressure: Measurement(value: 1_003.4, unit: .hectopascals),
                timestamp: start.addingTimeInterval(47 * 3_600),
                source: .weather,
                location: location,
                conditions: WeatherConditions(
                    temperature: Measurement(value: 11.2, unit: .celsius),
                    relativeHumidity: 24,
                    dewPoint: Measurement(value: -8.6, unit: .celsius),
                    apparentTemperature: Measurement(value: 6, unit: .celsius),
                    windSpeed: Measurement(value: 14.5, unit: .kilometersPerHour),
                    windGusts: Measurement(value: 26.6, unit: .kilometersPerHour),
                    precipitation: Measurement(value: 0, unit: .millimeters),
                    cloudCover: 0
                ),
                // The fixture's answer gives the ground's height at the place.
                elevation: Measurement(value: 1_597, unit: .meters)
            )
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: location,
                in: DateInterval(start: start, duration: 48 * 3_600),
                from: .forecast
            ).execute()

            #expect(actual.count == expectedCount)
            #expect(actual.first == expectedFirst)
            #expect(actual.last == expectedLast)
            #expect(actual.allSatisfy { $0.source == .weather && $0.location == location })
        }
    }

    @Test func aForecastRequestAsksForEveryVariableInFixedUnitsInGMTForEachDayTheHoursTouch() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.weatherHistoryService.useProduction()
            // 2026-12-14T22:00Z to 2026-12-15T02:00Z, which touches both days.
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_285_600), end: Date(timeIntervalSince1970: 1_797_300_000))
            let expectedPath = "/v1/forecast?latitude=39.74&longitude=-104.99"
                + "&hourly=pressure_msl,temperature_2m,relative_humidity_2m,dew_point_2m,apparent_temperature,"
                + "precipitation,cloud_cover,wind_speed_10m,wind_gusts_10m"
                + "&temperature_unit=celsius&wind_speed_unit=kmh&precipitation_unit=mm"
                + "&timezone=GMT&start_date=2026-12-14&end_date=2026-12-15"
            let sut = Container.weatherHistoryService()

            _ = try await sut.hourlyWeather(at: Coordinate(latitude: 39.74, longitude: -104.99), in: interval, from: .forecast).execute()

            verify(transport)
                .send(
                    .matching { $0.method == .get && $0.scheme == "https" && $0.authority == "api.open-meteo.com" && $0.path == expectedPath },
                    body: .value(nil)
                )
                .called(.once)
        }
    }

    @Test func aRequestNamesEnglishAsItsLanguageWhateverThePersonReads() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.weatherHistoryService.useProduction()
            let expected = "en"
            let sut = Container.weatherHistoryService()

            _ = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                from: .forecast
            ).execute()

            verify(transport).send(.matching { $0.headerFields[.acceptLanguage] == expected }, body: .value(nil)).called(.once)
        }
    }

    @Test func anArchiveRequestGoesToTheHistoricalWeatherAPIWithTheSameQuery() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "archive-2026-06-01", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://archive-api.open-meteo.com/v1/archive")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            // 2026-06-01T00:00Z, for the day.
            let start = Date(timeIntervalSince1970: 1_780_272_000)
            let expectedPath = "/v1/archive?latitude=39.74&longitude=-104.99"
                + "&hourly=pressure_msl,temperature_2m,relative_humidity_2m,dew_point_2m,apparent_temperature,"
                + "precipitation,cloud_cover,wind_speed_10m,wind_gusts_10m"
                + "&temperature_unit=celsius&wind_speed_unit=kmh&precipitation_unit=mm"
                + "&timezone=GMT&start_date=2026-06-01&end_date=2026-06-01"
            let expectedFirst = PressureReading(
                pressure: Measurement(value: 1_007.7, unit: .hectopascals),
                timestamp: start,
                source: .weather,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                conditions: WeatherConditions(
                    temperature: Measurement(value: 26.8, unit: .celsius),
                    relativeHumidity: 11,
                    dewPoint: Measurement(value: -6.1, unit: .celsius),
                    apparentTemperature: Measurement(value: 23.3, unit: .celsius),
                    windSpeed: Measurement(value: 4.3, unit: .kilometersPerHour),
                    windGusts: Measurement(value: 19.4, unit: .kilometersPerHour),
                    precipitation: Measurement(value: 0, unit: .millimeters),
                    cloudCover: 48
                ),
                // The fixture's answer gives the ground's height at the place.
                elevation: Measurement(value: 1_597, unit: .meters)
            )
            let expectedCount = 24
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: start, duration: 24 * 3_600),
                from: .archive
            ).execute()

            #expect(actual.count == expectedCount)
            #expect(actual.first == expectedFirst)
            verify(transport)
                .send(.matching { $0.authority == "archive-api.open-meteo.com" && $0.path == expectedPath }, body: .any)
                .called(.once)
        }
    }

    @Test func theCoordinatesAreRoundedToTwoDecimalPlacesBeforeTheyAreSentAndTheReadingsCarryThem() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.weatherHistoryService.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_206_400)
            let expectedLocation = Coordinate(latitude: 39.75, longitude: -104.99)
            let expectedQuery = "latitude=39.75&longitude=-104.99&"
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.745_1, longitude: -104.985_1),
                in: DateInterval(start: start, duration: 3_600),
                from: .forecast
            ).execute()

            #expect(actual.map(\.location) == [expectedLocation])
            verify(transport).send(.matching { $0.path?.contains(expectedQuery) == true }, body: .any).called(.once)
        }
    }

    // Halves exact in binary pin the tie-break: away from zero, on both sides of it.
    @Test(arguments: [(0.125, "0.13"), (-0.125, "-0.13"), (0.124_9, "0.12"), (-0.004, "-0.00"), (90.0, "90.00"), (-180.0, "-180.00")])
    func eachDegreeSentIsRoundedToTheNearestHundredthHalvesAwayFromZero(degrees: Double, expected: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.weatherHistoryService.useProduction()
            let expectedQuery = "latitude=\(expected)&longitude=\(expected)&"
            let sut = Container.weatherHistoryService()

            _ = try await sut.hourlyWeather(
                at: Coordinate(latitude: degrees, longitude: degrees),
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                from: .forecast
            ).execute()

            verify(transport).send(.matching { $0.path?.contains(expectedQuery) == true }, body: .any).called(.once)
        }
    }

    // 02:00 to 04:00 on 2026-12-14: the hours from 02:00 and 03:00, not the one from 04:00, which
    // starts at the end.
    @Test func onlyTheHoursFromTheIntervalsStartToBeforeItsEndComeBack() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.weatherHistoryService.useProduction()
            let two = Date(timeIntervalSince1970: 1_797_213_600)
            let three = Date(timeIntervalSince1970: 1_797_217_200)
            let expected = [two, three]
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: two, duration: 2 * 3_600),
                from: .forecast
            ).execute()

            #expect(actual.map(\.timestamp) == expected)
        }
    }

    // The whole of 2026-12-14, ending at midnight: the 15th isn't asked for.
    @Test func hoursEndingAtMidnightAskForTheDayBeforeItAlone() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.weatherHistoryService.useProduction()
            let expectedDays = "start_date=2026-12-14&end_date=2026-12-14"
            let expectedCount = 24
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 24 * 3_600),
                from: .forecast
            ).execute()

            #expect(actual.count == expectedCount)
            verify(transport).send(.matching { $0.path?.hasSuffix(expectedDays) == true }, body: .any).called(.once)
        }
    }

    // The fixture's 03:00 and 04:00 have no value.
    @Test func anHourTheSourceHasNoValueForIsLeftOut() async throws {
        try await withTestContainer {
            let fixture = try #require(
                Bundle.module.url(forResource: "forecast-2026-12-14-missing-hours", withExtension: "json", subdirectory: "Fixtures")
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
            Container.weatherHistoryService.useProduction()
            let two = Date(timeIntervalSince1970: 1_797_213_600)
            let expected = [two, two.addingTimeInterval(3 * 3_600)]
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: two, duration: 4 * 3_600),
                from: .forecast
            ).execute()

            #expect(actual.map(\.timestamp) == expected)
        }
    }

    // In the fixture, 05:00 has no temperature or apparent temperature, 06:00 no gusts, and 07:00
    // none of the rest at all; 02:00 has every value.
    @Test func aValueTheSourceHasNoneForIsNilAndTheHourStillComesBackWithTheRest() async throws {
        try await withTestContainer {
            let fixture = try #require(
                Bundle.module.url(forResource: "forecast-2026-12-14-missing-hours", withExtension: "json", subdirectory: "Fixtures")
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
            Container.weatherHistoryService.useProduction()
            let two = Date(timeIntervalSince1970: 1_797_213_600)
            let expected: [WeatherConditions?] = [
                WeatherConditions(
                    temperature: Measurement(value: -2.8, unit: .celsius),
                    relativeHumidity: 28,
                    dewPoint: Measurement(value: -18.8, unit: .celsius),
                    apparentTemperature: Measurement(value: -8, unit: .celsius),
                    windSpeed: Measurement(value: 10, unit: .kilometersPerHour),
                    windGusts: Measurement(value: 23, unit: .kilometersPerHour),
                    precipitation: Measurement(value: 0, unit: .millimeters),
                    cloudCover: 69
                ),
                WeatherConditions(
                    temperature: nil,
                    relativeHumidity: 33,
                    dewPoint: Measurement(value: -16.2, unit: .celsius),
                    apparentTemperature: nil,
                    windSpeed: Measurement(value: 6, unit: .kilometersPerHour),
                    windGusts: Measurement(value: 34.6, unit: .kilometersPerHour),
                    precipitation: Measurement(value: 0, unit: .millimeters),
                    cloudCover: 99
                ),
                WeatherConditions(
                    temperature: Measurement(value: -2.2, unit: .celsius),
                    relativeHumidity: 33,
                    dewPoint: Measurement(value: -16.3, unit: .celsius),
                    apparentTemperature: Measurement(value: -7.9, unit: .celsius),
                    windSpeed: Measurement(value: 13.8, unit: .kilometersPerHour),
                    windGusts: nil,
                    precipitation: Measurement(value: 0, unit: .millimeters),
                    cloudCover: 98
                ),
                WeatherConditions()
            ]
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: two, duration: 6 * 3_600),
                from: .forecast
            ).execute()

            #expect(actual.map(\.conditions) == expected)
        }
    }

    // The recorded answer with one series, or the hours, cut short by an hour, which the source
    // never sends.
    @Test(arguments: [
        "time", "pressure_msl", "temperature_2m", "relative_humidity_2m", "dew_point_2m", "apparent_temperature",
        "precipitation", "cloud_cover", "wind_speed_10m", "wind_gusts_10m"
    ])
    func anAnswerWithASeriesOfAnotherLengthThanTheHoursThrowsMalformedResponse(series: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            var hourly = try #require(answer["hourly"] as? [String: Any])
            let values = try #require(hourly[series] as? [Any])
            hourly[series] = Array(values.dropLast())
            answer["hourly"] = hourly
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
            Container.weatherHistoryService.useProduction()
            let sut = Container.weatherHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyWeather(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                    from: .forecast
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    // The recorded answer without the pressure, or without its unit: the one series every reading
    // needs.
    @Test(arguments: ["hourly", "hourly_units"])
    func anAnswerMissingThePressureOrItsUnitThrowsMalformedResponse(part: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.weatherHistoryService.useProduction()
            let sut = Container.weatherHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyWeather(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                    from: .forecast
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    // The recorded answer holding a condition's series but not its unit, which leaves no way to
    // tell the values are in the one the request named.
    @Test(arguments: [
        "temperature_2m", "relative_humidity_2m", "dew_point_2m", "apparent_temperature", "precipitation", "cloud_cover",
        "wind_speed_10m", "wind_gusts_10m"
    ])
    func aConditionTheAnswerHoldsWithoutItsUnitThrowsMalformedResponse(series: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            var units = try #require(answer["hourly_units"] as? [String: Any])
            units[series] = nil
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
            Container.weatherHistoryService.useProduction()
            let sut = Container.weatherHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyWeather(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                    from: .forecast
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    // The recorded answer without one condition's series, with its unit or without: every hour
    // still comes back, with that condition nil and the pressure and the rest as recorded. The
    // first hour, 00:00, as the first test reads it, but for the one left out.
    @Test(arguments: [
        "temperature_2m", "relative_humidity_2m", "dew_point_2m", "apparent_temperature", "precipitation", "cloud_cover",
        "wind_speed_10m", "wind_gusts_10m"
    ], [true, false])
    func aConditionTheAnswerLeavesOutIsNilAtEveryHourAndTheRestStillComeBack(series: String, keepsItsUnit: Bool) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            var hourly = try #require(answer["hourly"] as? [String: Any])
            hourly[series] = nil
            answer["hourly"] = hourly
            if !keepsItsUnit {
                var units = try #require(answer["hourly_units"] as? [String: Any])
                units[series] = nil
                answer["hourly_units"] = units
            }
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
            Container.weatherHistoryService.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_206_400)
            let location = Coordinate(latitude: 39.74, longitude: -104.99)
            let temperature = Measurement(value: -0.5, unit: UnitTemperature.celsius)
            let dewPoint = Measurement(value: -20.2, unit: UnitTemperature.celsius)
            let apparent = Measurement(value: -4.8, unit: UnitTemperature.celsius)
            let wind = Measurement(value: 3.6, unit: UnitSpeed.kilometersPerHour)
            let gusts = Measurement(value: 38.9, unit: UnitSpeed.kilometersPerHour)
            let precipitation = Measurement(value: 0, unit: UnitLength.millimeters)
            let expectedConditions: [String: WeatherConditions] = [
                "temperature_2m": WeatherConditions(
                    relativeHumidity: 21, dewPoint: dewPoint, apparentTemperature: apparent, windSpeed: wind, windGusts: gusts,
                    precipitation: precipitation, cloudCover: 5
                ),
                "relative_humidity_2m": WeatherConditions(
                    temperature: temperature, dewPoint: dewPoint, apparentTemperature: apparent, windSpeed: wind, windGusts: gusts,
                    precipitation: precipitation, cloudCover: 5
                ),
                "dew_point_2m": WeatherConditions(
                    temperature: temperature, relativeHumidity: 21, apparentTemperature: apparent, windSpeed: wind, windGusts: gusts,
                    precipitation: precipitation, cloudCover: 5
                ),
                "apparent_temperature": WeatherConditions(
                    temperature: temperature, relativeHumidity: 21, dewPoint: dewPoint, windSpeed: wind, windGusts: gusts,
                    precipitation: precipitation, cloudCover: 5
                ),
                "precipitation": WeatherConditions(
                    temperature: temperature, relativeHumidity: 21, dewPoint: dewPoint, apparentTemperature: apparent, windSpeed: wind,
                    windGusts: gusts, cloudCover: 5
                ),
                "cloud_cover": WeatherConditions(
                    temperature: temperature, relativeHumidity: 21, dewPoint: dewPoint, apparentTemperature: apparent, windSpeed: wind,
                    windGusts: gusts, precipitation: precipitation
                ),
                "wind_speed_10m": WeatherConditions(
                    temperature: temperature, relativeHumidity: 21, dewPoint: dewPoint, apparentTemperature: apparent, windGusts: gusts,
                    precipitation: precipitation, cloudCover: 5
                ),
                "wind_gusts_10m": WeatherConditions(
                    temperature: temperature, relativeHumidity: 21, dewPoint: dewPoint, apparentTemperature: apparent, windSpeed: wind,
                    precipitation: precipitation, cloudCover: 5
                )
            ]
            let expectedCount = 48
            let expectedFirst = PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: start,
                source: .weather,
                location: location,
                conditions: expectedConditions[series, default: WeatherConditions()],
                // The fixture's answer gives the ground's height at the place.
                elevation: Measurement(value: 1_597, unit: .meters)
            )
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(at: location, in: DateInterval(start: start, duration: 48 * 3_600), from: .forecast).execute()

            #expect(actual.count == expectedCount)
            #expect(actual.first == expectedFirst)
        }
    }

    // The recorded answer saying one series is in another unit than the request named; its numbers
    // would be kept as though they were in the one it named.
    @Test(arguments: [
        ("pressure_msl", "inHg"), ("temperature_2m", "°F"), ("relative_humidity_2m", "fraction"), ("dew_point_2m", "°F"),
        ("apparent_temperature", "°F"), ("precipitation", "inch"), ("cloud_cover", "fraction"), ("wind_speed_10m", "mp/h"),
        ("wind_gusts_10m", "m/s")
    ])
    func anAnswerInAnotherUnitThanTheRequestNamedThrowsMalformedResponse(series: String, unit: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.weatherHistoryService.useProduction()
            let sut = Container.weatherHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyWeather(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                    from: .forecast
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    @Test(arguments: [TransportFailure.notSent, .timedOut, .connectionLost, .other])
    func aRequestThatGetsNoAnswerThrowsTransportFailed(failure: TransportFailure) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willThrow(failure)
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            let sut = Container.weatherHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyWeather(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                    from: .forecast
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.transportFailed) { try await execute() }
        }
    }

    @Test(arguments: [HTTPResponse.Status.badRequest, .notFound])
    func aRequestTheSourceRefusesThrowsRejected(status: HTTPResponse.Status) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(#"{"error":true,"reason":"Parameter 'start_date' is out of allowed range"}"#.utf8),
                response: HTTPResponse(status: status, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            let sut = Container.weatherHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyWeather(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                    from: .forecast
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.rejected) { try await execute() }
        }
    }

    @Test(arguments: [HTTPResponse.Status.tooManyRequests, .internalServerError, .badGateway, .serviceUnavailable])
    func aRequestTheSourceFailsOrIsTooBusyForThrowsUnavailable(status: HTTPResponse.Status) async throws {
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
            Container.weatherHistoryService.useProduction()
            let sut = Container.weatherHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyWeather(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                    from: .forecast
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.unavailable) { try await execute() }
        }
    }

    @Test(arguments: [
        "not JSON",
        "{}",
        #"{"hourly":{"time":["2026-12-14T00:00"]}}"#,
        #"{"hourly":{"time":["2026-12-14T00:00","2026-12-14T01:00"],"pressure_msl":[1015.7]}}"#,
        #"{"hourly":{"time":["2026-12-14 00:00"],"pressure_msl":[1015.7]}}"#,
        #"{"hourly":{"time":["2026-12-14T00:00:00"],"pressure_msl":[1015.7]}}"#,
        #"{"hourly":{"time":["2026-12-14T00:00"],"pressure_msl":["high"]}}"#
    ])
    func anAnswerThatIsNotHourlyWeatherThrowsMalformedResponse(body: String) async throws {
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
            Container.weatherHistoryService.useProduction()
            let sut = Container.weatherHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyWeather(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                    from: .forecast
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    @Test(arguments: [HTTPResponse.Status.ok, .noContent])
    func anAnswerWithNoBodyThrowsMalformedResponse(status: HTTPResponse.Status) async throws {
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
            Container.weatherHistoryService.useProduction()
            let sut = Container.weatherHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyWeather(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                    from: .forecast
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    @Test func anAnswerThatIsNotJSONByItsContentTypeThrowsMalformedResponse() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.weatherHistoryService.useProduction()
            let sut = Container.weatherHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyWeather(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                    from: .forecast
                ).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
        }
    }

    // A mocked client, whose request waits on a gate nothing opens until it is cancelled.
    @Test func aRequestCancelledBeforeItsAnswerThrowsCancellationError() async throws {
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
            Container.weatherHistoryService.useProduction()
            let sut = Container.weatherHistoryService()
            let work = sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600),
                from: .forecast
            )
            let request = Task { try await work.execute() }
            try await sent.execute()

            request.cancel()

            await #expect(throws: CancellationError.self) { try await request.value }
        }
    }

    // Denver's grid cell stands 1,597 meters above the sea in the recorded answer.
    @Test func everyReadingCarriesTheGroundsHeightTheAnswerGives() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.weatherHistoryService.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_206_400)
            let expected = Measurement(value: 1_597, unit: UnitLength.meters)
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: start, duration: 48 * 3_600),
                from: .forecast
            ).execute()

            #expect(!actual.isEmpty)
            #expect(actual.allSatisfy { $0.elevation == expected })
        }
    }

    // The height feeds only the travel, which goes without it, so its absence fails nothing.
    @Test func anAnswerWithoutTheGroundsHeightStillGivesItsReadingsWithNone() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            answer.removeValue(forKey: "elevation")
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
            Container.weatherHistoryService.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_206_400)
            let expectedCount = 48
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: start, duration: 48 * 3_600),
                from: .forecast
            ).execute()

            #expect(actual.count == expectedCount)
            #expect(actual.allSatisfy { $0.elevation == nil })
        }
    }

    // A height the source writes as something else than a number costs the travel alone, never the
    // weather.
    @Test func anAnswerWhoseHeightIsntANumberStillGivesItsReadingsWithNone() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            answer["elevation"] = "high"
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
            Container.weatherHistoryService.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_206_400)
            let expectedCount = 48
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: start, duration: 48 * 3_600),
                from: .forecast
            ).execute()

            #expect(actual.count == expectedCount)
            #expect(actual.allSatisfy { $0.elevation == nil })
        }
    }

    // JSON's null reads as no height at all.
    @Test func anAnswerWhoseHeightIsNullStillGivesItsReadingsWithNone() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "forecast-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            answer["elevation"] = NSNull()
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
            Container.weatherHistoryService.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_206_400)
            let expectedCount = 48
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlyWeather(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: start, duration: 48 * 3_600),
                from: .forecast
            ).execute()

            #expect(actual.count == expectedCount)
            #expect(actual.allSatisfy { $0.elevation == nil })
        }
    }
}

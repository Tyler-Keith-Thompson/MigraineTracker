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
    @Test func theForecastsAnswerIsOneReadingAnHourMarkedAsTheWeatherSourcesAtTheLocationSent() async throws {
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
                location: location
            )
            let expectedLast = PressureReading(
                pressure: Measurement(value: 1_003.4, unit: .hectopascals),
                timestamp: start.addingTimeInterval(47 * 3_600),
                source: .weather,
                location: location
            )
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlySeaLevelPressure(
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

    @Test func aForecastRequestAsksForTheSeaLevelPressureInGMTForEachDayTheHoursTouch() async throws {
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
                + "&hourly=pressure_msl&timezone=GMT&start_date=2026-12-14&end_date=2026-12-15"
            let sut = Container.weatherHistoryService()

            _ = try await sut.hourlySeaLevelPressure(at: Coordinate(latitude: 39.74, longitude: -104.99), in: interval, from: .forecast).execute()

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

            _ = try await sut.hourlySeaLevelPressure(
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
                + "&hourly=pressure_msl&timezone=GMT&start_date=2026-06-01&end_date=2026-06-01"
            let expectedFirst = PressureReading(
                pressure: Measurement(value: 1_007.7, unit: .hectopascals),
                timestamp: start,
                source: .weather,
                location: Coordinate(latitude: 39.74, longitude: -104.99)
            )
            let expectedCount = 24
            let sut = Container.weatherHistoryService()

            let actual = try await sut.hourlySeaLevelPressure(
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

            let actual = try await sut.hourlySeaLevelPressure(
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

            _ = try await sut.hourlySeaLevelPressure(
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

            let actual = try await sut.hourlySeaLevelPressure(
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

            let actual = try await sut.hourlySeaLevelPressure(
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

            let actual = try await sut.hourlySeaLevelPressure(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: two, duration: 4 * 3_600),
                from: .forecast
            ).execute()

            #expect(actual.map(\.timestamp) == expected)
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
                _ = try await sut.hourlySeaLevelPressure(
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
                _ = try await sut.hourlySeaLevelPressure(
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
                _ = try await sut.hourlySeaLevelPressure(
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
    func anAnswerThatIsNotHourlyPressureThrowsMalformedResponse(body: String) async throws {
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
                _ = try await sut.hourlySeaLevelPressure(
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
                _ = try await sut.hourlySeaLevelPressure(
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
                _ = try await sut.hourlySeaLevelPressure(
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
            let work = sut.hourlySeaLevelPressure(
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
}

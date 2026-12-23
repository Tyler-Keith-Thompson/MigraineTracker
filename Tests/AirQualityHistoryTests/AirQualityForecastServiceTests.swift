import Afluent
import AirQualityHistory
import BarometerService
import DependencyInjection
import Foundation
import Logging
import Mockable
import RESTServiceURLSession
import Testing
import URLMacro

// The real service and client over a mocked transport, answering with Open-Meteo's answer recorded
// in Fixtures/ (see its README), read as a forecast asked for at 2026-12-14T10:30Z
// (1_797_244_200). 1_797_206_400 is 2026-12-14T00:00Z.
@Suite(.timeLimit(.minutes(1)))
struct AirQualityForecastServiceTests {
    @Test func theForecastIsOneReadingAnHourFromTheHourHoldingNowToTheAnswersEnd() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "denver-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityForecastService.useProduction()
            let midnight = Date(timeIntervalSince1970: 1_797_206_400)
            let now = Date(timeIntervalSince1970: 1_797_244_200)
            let expectedCount = 38
            let expectedFirst = AirQualityReading(
                timestamp: midnight.addingTimeInterval(10 * 3_600),
                airQuality: AirQuality(pm25: 27.3, pm10: 27.9, ozone: 1, nitrogenDioxide: 70, usAirQualityIndex: 68)
            )
            let expectedLast = AirQualityReading(
                timestamp: midnight.addingTimeInterval(47 * 3_600),
                airQuality: AirQuality(pm25: 12.4, pm10: 12.6, ozone: 54, nitrogenDioxide: 34.8, usAirQualityIndex: 56)
            )
            let sut = Container.airQualityForecastService()

            let actual = try await sut.hourlyAirQualityForecast(at: Coordinate(latitude: 39.74, longitude: -104.99), from: now).execute()

            #expect(actual.count == expectedCount)
            #expect(actual.first == expectedFirst)
            #expect(actual.last == expectedLast)
        }
    }

    // Now on the hour: that hour holds it, so it is the first kept.
    @Test func nowOnTheHourKeepsThatHourFirst() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "denver-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityForecastService.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_206_400 + 47 * 3_600)
            let expected = [now]
            let sut = Container.airQualityForecastService()

            let actual = try await sut.hourlyAirQualityForecast(at: Coordinate(latitude: 39.74, longitude: -104.99), from: now).execute()

            #expect(actual.map(\.timestamp) == expected)
        }
    }

    @Test func aForecastRequestAsksForEveryVariableInGMTForFiveDays() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "denver-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityForecastService.useProduction()
            let expectedPath = "/v1/air-quality?latitude=39.74&longitude=-104.99"
                + "&hourly=pm2_5,pm10,ozone,nitrogen_dioxide,us_aqi,alder_pollen,birch_pollen,grass_pollen,mugwort_pollen,"
                + "olive_pollen,ragweed_pollen&timezone=GMT&forecast_days=5"
            let sut = Container.airQualityForecastService()

            _ = try await sut.hourlyAirQualityForecast(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                from: Date(timeIntervalSince1970: 1_797_244_200)
            ).execute()

            verify(transport)
                .send(
                    .matching {
                        $0.method == .get && $0.scheme == "https" && $0.authority == "air-quality-api.open-meteo.com" && $0.path == expectedPath
                    },
                    body: .value(nil)
                )
                .called(.once)
        }
    }

    @Test func aForecastRequestNamesEnglishAsItsLanguageWhateverThePersonReads() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "denver-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityForecastService.useProduction()
            let expected = "en"
            let sut = Container.airQualityForecastService()

            _ = try await sut.hourlyAirQualityForecast(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                from: Date(timeIntervalSince1970: 1_797_244_200)
            ).execute()

            verify(transport).send(.matching { $0.headerFields[.acceptLanguage] == expected }, body: .value(nil)).called(.once)
        }
    }

    // Halves exact in binary pin the tie-break: away from zero, on both sides of it.
    @Test(arguments: [(0.125, "0.13"), (-0.125, "-0.13"), (0.124_9, "0.12"), (-0.004, "-0.00")])
    func eachDegreeSentForTheForecastIsRoundedToTheNearestHundredth(degrees: Double, expected: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "denver-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityForecastService.useProduction()
            let sut = Container.airQualityForecastService()

            _ = try await sut.hourlyAirQualityForecast(
                at: Coordinate(latitude: degrees, longitude: degrees),
                from: Date(timeIntervalSince1970: 1_797_244_200)
            ).execute()

            verify(transport)
                .send(
                    .matching { $0.path?.contains("latitude=\(expected)&longitude=\(expected)&") == true },
                    body: .value(nil)
                )
                .called(.once)
        }
    }

    @Test(arguments: [TransportFailure.notSent, .timedOut, .connectionLost, .other])
    func aForecastRequestThatGetsNoAnswerThrowsTransportFailed(failure: TransportFailure) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willThrow(failure)
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityForecastService.useProduction()
            let sut = Container.airQualityForecastService()

            func execute() async throws {
                _ = try await sut.hourlyAirQualityForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_244_200)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.transportFailed) { try await execute() }
        }
    }

    @Test(arguments: [HTTPResponse.Status.badRequest, .notFound])
    func aForecastRequestTheSourceRefusesThrowsRejected(status: HTTPResponse.Status) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(#"{"reason":"Forecast days is invalid","error":true}"#.utf8),
                response: HTTPResponse(status: status, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityForecastService.useProduction()
            let sut = Container.airQualityForecastService()

            func execute() async throws {
                _ = try await sut.hourlyAirQualityForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_244_200)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.rejected) { try await execute() }
        }
    }

    @Test(arguments: [HTTPResponse.Status.tooManyRequests, .internalServerError, .badGateway, .serviceUnavailable])
    func aForecastRequestTheSourceFailsOrIsTooBusyForThrowsUnavailable(status: HTTPResponse.Status) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data("Service Unavailable".utf8),
                response: HTTPResponse(status: status, headerFields: [.contentType: "text/plain"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityForecastService.useProduction()
            let sut = Container.airQualityForecastService()

            func execute() async throws {
                _ = try await sut.hourlyAirQualityForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_244_200)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.unavailable) { try await execute() }
        }
    }

    // The recorded answer saying one series is in another unit than the source's own.
    @Test(arguments: [("pm2_5", "ppb"), ("us_aqi", "EAQI"), ("birch_pollen", "μg/m³")])
    func aForecastInAnotherUnitThanTheSourcesOwnThrowsMalformedResponse(series: String, unit: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "denver-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            var units = try #require(answer["hourly_units"] as? [String: Any])
            units[series] = unit
            answer["hourly_units"] = units
            let body = try JSONSerialization.data(withJSONObject: answer)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityForecastService.useProduction()
            let sut = Container.airQualityForecastService()

            func execute() async throws {
                _ = try await sut.hourlyAirQualityForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_244_200)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.malformedResponse) { try await execute() }
        }
    }

    @Test func aForecastOfAnotherShapeThrowsMalformedResponse() async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(#"{"hourly":{"time":[]}}"#.utf8),
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityForecastService.useProduction()
            let sut = Container.airQualityForecastService()

            func execute() async throws {
                _ = try await sut.hourlyAirQualityForecast(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    from: Date(timeIntervalSince1970: 1_797_244_200)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.malformedResponse) { try await execute() }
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
            Container.airQualityHistoryTransport.register { MockRESTServiceTransport() }
            Container.airQualityForecastService.useProduction()
            let sut = Container.airQualityForecastService()
            let work = sut.hourlyAirQualityForecast(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                from: Date(timeIntervalSince1970: 1_797_244_200)
            )
            let request = Task { try await work.execute() }
            try await sent.execute()

            request.cancel()

            await #expect(throws: CancellationError.self) { try await request.value }
        }
    }
}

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

// The real service and client over a mocked transport, answering with Open-Meteo's answers recorded
// in Fixtures/ (see its README). 1_797_206_400 is 2026-12-14T00:00Z.
@Suite(.timeLimit(.minutes(1)))
struct AirQualityHistoryServiceTests {
    @Test func theAnswerIsOneReadingAnHourWithEveryPollutantAndNoPollenWhereNoneIsModelled() async throws {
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
            Container.airQualityHistoryService.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_206_400)
            let expectedCount = 48
            let expectedFirst = AirQualityReading(
                timestamp: start,
                airQuality: AirQuality(pm25: 15.1, pm10: 15.5, ozone: 47, nitrogenDioxide: 41.4, usAirQualityIndex: 64)
            )
            let expectedLast = AirQualityReading(
                timestamp: start.addingTimeInterval(47 * 3_600),
                airQuality: AirQuality(pm25: 12.4, pm10: 12.6, ozone: 54, nitrogenDioxide: 34.8, usAirQualityIndex: 56)
            )
            let sut = Container.airQualityHistoryService()

            let actual = try await sut.hourlyAirQuality(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: start, duration: 48 * 3_600)
            ).execute()

            #expect(actual.count == expectedCount)
            #expect(actual.first == expectedFirst)
            #expect(actual.last == expectedLast)
        }
    }

    @Test func whereThePollenIsModelledEachHourCarriesIt() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "berlin-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
            Container.airQualityHistoryService.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_206_400)
            let expectedCount = 24
            let expectedFirst = AirQualityReading(
                timestamp: start,
                airQuality: AirQuality(
                    pm25: 9.9, pm10: 11.7, ozone: 35, nitrogenDioxide: 10.5, usAirQualityIndex: 42, alderPollen: 0, birchPollen: 0,
                    grassPollen: 0, mugwortPollen: 0, olivePollen: 0, ragweedPollen: 0
                )
            )
            let sut = Container.airQualityHistoryService()

            let actual = try await sut.hourlyAirQuality(
                at: Coordinate(latitude: 52.52, longitude: 13.41),
                in: DateInterval(start: start, duration: 24 * 3_600)
            ).execute()

            #expect(actual.count == expectedCount)
            #expect(actual.first == expectedFirst)
            #expect(actual.allSatisfy { $0.airQuality.ragweedPollen != nil && $0.airQuality.alderPollen != nil })
        }
    }

    @Test func aRequestAsksForEveryVariableInGMTForEachDayTheHoursTouch() async throws {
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
            Container.airQualityHistoryService.useProduction()
            // 2026-12-14T22:00Z to 2026-12-15T02:00Z, which touches both days.
            let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_285_600), end: Date(timeIntervalSince1970: 1_797_300_000))
            let expectedPath = "/v1/air-quality?latitude=39.74&longitude=-104.99"
                + "&hourly=pm2_5,pm10,ozone,nitrogen_dioxide,us_aqi,alder_pollen,birch_pollen,grass_pollen,mugwort_pollen,"
                + "olive_pollen,ragweed_pollen&timezone=GMT&start_date=2026-12-14&end_date=2026-12-15"
            let sut = Container.airQualityHistoryService()

            _ = try await sut.hourlyAirQuality(at: Coordinate(latitude: 39.74, longitude: -104.99), in: interval).execute()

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

    @Test func aRequestForAirQualityNamesEnglishAsItsLanguageWhateverThePersonReads() async throws {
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
            Container.airQualityHistoryService.useProduction()
            let expected = "en"
            let sut = Container.airQualityHistoryService()

            _ = try await sut.hourlyAirQuality(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
            ).execute()

            verify(transport).send(.matching { $0.headerFields[.acceptLanguage] == expected }, body: .value(nil)).called(.once)
        }
    }

    // Halves exact in binary pin the tie-break: away from zero, on both sides of it.
    @Test(arguments: [(0.125, "0.13"), (-0.125, "-0.13"), (0.124_9, "0.12"), (-0.004, "-0.00"), (90.0, "90.00"), (-180.0, "-180.00")])
    func eachDegreeSentForAirQualityIsRoundedToTheNearestHundredthHalvesAwayFromZero(degrees: Double, expected: String) async throws {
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
            Container.airQualityHistoryService.useProduction()
            let expectedQuery = "latitude=\(expected)&longitude=\(expected)&"
            let sut = Container.airQualityHistoryService()

            _ = try await sut.hourlyAirQuality(
                at: Coordinate(latitude: degrees, longitude: degrees),
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
            ).execute()

            verify(transport).send(.matching { $0.path?.contains(expectedQuery) == true }, body: .any).called(.once)
        }
    }

    // 02:00 to 04:00 on 2026-12-14: the hours from 02:00 and 03:00, not the one from 04:00, which
    // starts at the end.
    @Test func onlyTheAirQualityHoursFromTheIntervalsStartToBeforeItsEndComeBack() async throws {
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
            Container.airQualityHistoryService.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_213_600)
            let expected = [start, start.addingTimeInterval(3_600)]
            let sut = Container.airQualityHistoryService()

            let actual = try await sut.hourlyAirQuality(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: start, duration: 2 * 3_600)
            ).execute()

            #expect(actual.map(\.timestamp) == expected)
        }
    }

    // The hours of 2026-12-14 up to midnight: the last starts at 23:00 on the 14th, so the 15th
    // isn't asked for.
    @Test func airQualityHoursEndingAtMidnightAskForTheDayBeforeItAlone() async throws {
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
            Container.airQualityHistoryService.useProduction()
            let expectedQuery = "start_date=2026-12-14&end_date=2026-12-14"
            let sut = Container.airQualityHistoryService()

            _ = try await sut.hourlyAirQuality(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 24 * 3_600)
            ).execute()

            verify(transport).send(.matching { $0.path?.hasSuffix(expectedQuery) == true }, body: .any).called(.once)
        }
    }

    // Half an hour from midnight on the 15th: shorter than an hour, so it holds its start alone and
    // asks for the 15th, not the 14th its end less an hour falls on.
    @Test func airQualityHoursShorterThanAnHourAskForTheDayOfTheirStart() async throws {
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
            Container.airQualityHistoryService.useProduction()
            let expectedQuery = "start_date=2026-12-15&end_date=2026-12-15"
            let sut = Container.airQualityHistoryService()

            _ = try await sut.hourlyAirQuality(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_292_800), duration: 1_800)
            ).execute()

            verify(transport).send(.matching { $0.path?.hasSuffix(expectedQuery) == true }, body: .any).called(.once)
        }
    }

    // 03:00 to 06:00: the PM2.5 missing at 03:00, the US AQI at 04:00, and every value at 05:00,
    // which still comes back, with nothing in it.
    @Test func aValueTheSourceHasNoneForIsNilAndAnHourWithNoneAtAllStillComesBack() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(
                forResource: "denver-2026-12-14-missing-hours",
                withExtension: "json",
                subdirectory: "Fixtures"
            ))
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
            Container.airQualityHistoryService.useProduction()
            let start = Date(timeIntervalSince1970: 1_797_217_200)
            let expected = [
                AirQuality(pm10: 30.2, ozone: 13, nitrogenDioxide: 69.5, usAirQualityIndex: 64),
                AirQuality(pm25: 32.7, pm10: 33.2, ozone: 7, nitrogenDioxide: 73.7),
                AirQuality()
            ]
            let sut = Container.airQualityHistoryService()

            let actual = try await sut.hourlyAirQuality(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: start, duration: 3 * 3_600)
            ).execute()

            #expect(actual.map(\.airQuality) == expected)
        }
    }

    // The recorded answer with one series, or the hours, cut short by an hour, which the source
    // never sends.
    @Test(arguments: [
        "time", "pm2_5", "pm10", "ozone", "nitrogen_dioxide", "us_aqi", "alder_pollen", "birch_pollen", "grass_pollen", "mugwort_pollen",
        "olive_pollen", "ragweed_pollen"
    ])
    func anAirQualityAnswerWithASeriesOfAnotherLengthThanTheHoursThrowsMalformedResponse(series: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "denver-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyAirQuality(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.malformedResponse) { try await execute() }
        }
    }

    // The recorded answer holding a series but not its unit, which leaves no way to tell the values
    // are in the source's own.
    @Test(arguments: [
        "pm2_5", "pm10", "ozone", "nitrogen_dioxide", "us_aqi", "alder_pollen", "birch_pollen", "grass_pollen", "mugwort_pollen",
        "olive_pollen", "ragweed_pollen"
    ])
    func anAirQualitySeriesTheAnswerHoldsWithoutItsUnitThrowsMalformedResponse(series: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "denver-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            var units = try #require(answer["hourly_units"] as? [String: Any])
            units[series] = nil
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
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyAirQuality(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.malformedResponse) { try await execute() }
        }
    }

    // The recorded Berlin answer without one series, with its unit or without: every hour still comes
    // back, with that value nil and the rest as recorded. The first hour, 00:00, as the pollen test
    // reads it, but for the one left out.
    @Test(arguments: [
        "pm2_5", "pm10", "ozone", "nitrogen_dioxide", "us_aqi", "alder_pollen", "birch_pollen", "grass_pollen", "mugwort_pollen",
        "olive_pollen", "ragweed_pollen"
    ], [true, false])
    func anAirQualitySeriesTheAnswerLeavesOutIsNilAtEveryHourAndTheRestStillComeBack(series: String, keepsItsUnit: Bool) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "berlin-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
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
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityHistoryService.useProduction()
            var values: [String: Double] = [
                "pm2_5": 9.9, "pm10": 11.7, "ozone": 35, "nitrogen_dioxide": 10.5, "us_aqi": 42, "alder_pollen": 0, "birch_pollen": 0,
                "grass_pollen": 0, "mugwort_pollen": 0, "olive_pollen": 0, "ragweed_pollen": 0
            ]
            values[series] = nil
            let expectedCount = 24
            let expectedFirst = AirQuality(
                pm25: values["pm2_5"],
                pm10: values["pm10"],
                ozone: values["ozone"],
                nitrogenDioxide: values["nitrogen_dioxide"],
                usAirQualityIndex: values["us_aqi"],
                alderPollen: values["alder_pollen"],
                birchPollen: values["birch_pollen"],
                grassPollen: values["grass_pollen"],
                mugwortPollen: values["mugwort_pollen"],
                olivePollen: values["olive_pollen"],
                ragweedPollen: values["ragweed_pollen"]
            )
            let sut = Container.airQualityHistoryService()

            let actual = try await sut.hourlyAirQuality(
                at: Coordinate(latitude: 52.52, longitude: 13.41),
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 24 * 3_600)
            ).execute()

            #expect(actual.count == expectedCount)
            #expect(actual.first?.airQuality == expectedFirst)
        }
    }

    // The recorded answer saying one series is in another unit than the source's own; its numbers
    // would be kept as though they were in that one.
    @Test(arguments: [
        ("pm2_5", "ppb"), ("pm10", "mg/m³"), ("ozone", "ppm"), ("nitrogen_dioxide", "ppb"), ("us_aqi", "EAQI"),
        ("alder_pollen", "grains/l"), ("birch_pollen", "μg/m³"), ("grass_pollen", "grains/m³ "), ("mugwort_pollen", ""),
        ("olive_pollen", "grains"), ("ragweed_pollen", "USAQI")
    ])
    func anAirQualityAnswerInAnotherUnitThanTheSourcesOwnThrowsMalformedResponse(series: String, unit: String) async throws {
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
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyAirQuality(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.malformedResponse) { try await execute() }
        }
    }

    // The micro sign (U+00B5) in place of the Greek mu (U+03BC) the source writes: the same unit.
    @Test(arguments: ["pm2_5", "pm10", "ozone", "nitrogen_dioxide"])
    func microgramsWrittenWithTheMicroSignAreTheSameUnit(series: String) async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "denver-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            var units = try #require(answer["hourly_units"] as? [String: Any])
            units[series] = "\u{00B5}g/m³"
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
            Container.airQualityHistoryService.useProduction()
            let expected = AirQuality(pm25: 15.1, pm10: 15.5, ozone: 47, nitrogenDioxide: 41.4, usAirQualityIndex: 64)
            let sut = Container.airQualityHistoryService()

            let actual = try await sut.hourlyAirQuality(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
            ).execute()

            #expect(actual.map(\.airQuality) == [expected])
        }
    }

    @Test(arguments: [TransportFailure.notSent, .timedOut, .connectionLost, .other])
    func anAirQualityRequestThatGetsNoAnswerThrowsTransportFailed(failure: TransportFailure) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willThrow(failure)
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyAirQuality(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.transportFailed) { try await execute() }
        }
    }

    // The body the source sends for an end date before the start date.
    @Test(arguments: [HTTPResponse.Status.badRequest, .notFound])
    func anAirQualityRequestTheSourceRefusesThrowsRejected(status: HTTPResponse.Status) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(#"{"reason":"End-date must be larger or equals than start-date","error":true}"#.utf8),
                response: HTTPResponse(status: status, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyAirQuality(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.rejected) { try await execute() }
        }
    }

    @Test(arguments: [HTTPResponse.Status.tooManyRequests, .internalServerError, .badGateway, .serviceUnavailable])
    func anAirQualityRequestTheSourceFailsOrIsTooBusyForThrowsUnavailable(status: HTTPResponse.Status) async throws {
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
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyAirQuality(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.unavailable) { try await execute() }
        }
    }

    @Test(arguments: [
        "not JSON",
        "{}",
        #"{"hourly_units":{}}"#,
        #"{"hourly":{"time":["2026-12-14T00:00"]}}"#,
        #"{"hourly_units":{"pm2_5":"μg/m³"},"hourly":{"pm2_5":[15.1]}}"#,
        #"{"hourly_units":{"pm2_5":"μg/m³"},"hourly":{"time":["2026-12-14 00:00"],"pm2_5":[15.1]}}"#,
        #"{"hourly_units":{"pm2_5":"μg/m³"},"hourly":{"time":["2026-12-14T00:00:00"],"pm2_5":[15.1]}}"#,
        #"{"hourly_units":{"pm2_5":"μg/m³"},"hourly":{"time":["2026-12-14T00:00"],"pm2_5":["low"]}}"#,
        #"{"hourly_units":{"pm2_5":5},"hourly":{"time":["2026-12-14T00:00"],"pm2_5":[15.1]}}"#
    ])
    func anAnswerThatIsNotHourlyAirQualityThrowsMalformedResponse(body: String) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(body.utf8),
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyAirQuality(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.malformedResponse) { try await execute() }
        }
    }

    @Test(arguments: [HTTPResponse.Status.ok, .noContent])
    func anAirQualityAnswerWithNoBodyThrowsMalformedResponse(status: HTTPResponse.Status) async throws {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(),
                response: HTTPResponse(status: status, headerFields: [.contentType: "application/json; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyAirQuality(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.malformedResponse) { try await execute() }
        }
    }

    @Test func anAirQualityAnswerThatIsNotJSONByItsContentTypeThrowsMalformedResponse() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "denver-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            let body = try Data(contentsOf: fixture)
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: body,
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "text/html"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyAirQuality(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.malformedResponse) { try await execute() }
        }
    }

    // A captive portal's sign-in page, as a hotel's Wi-Fi answers any request until the person signs
    // in: a 200 that isn't the source's answer.
    @Test func aCaptivePortalsPageInPlaceOfTheAirQualityThrowsMalformedResponse() async {
        await withTestContainer {
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data("<!DOCTYPE html><html><body><form>Sign in to use the Wi-Fi</form></body></html>".utf8),
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "text/html; charset=utf-8"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyAirQuality(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.malformedResponse) { try await execute() }
        }
    }

    // The recorded answer with its second hour written as its first, which the source never sends:
    // two airs for one hour, and nothing saying which is the source's. Refused even though the
    // interval asked for holds the first hour alone.
    @Test func anAirQualityAnswerGivingAnHourTwiceThrowsMalformedResponse() async throws {
        try await withTestContainer {
            let fixture = try #require(Bundle.module.url(forResource: "denver-2026-12-14", withExtension: "json", subdirectory: "Fixtures"))
            var answer = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: fixture)) as? [String: Any])
            var hourly = try #require(answer["hourly"] as? [String: Any])
            var times = try #require(hourly["time"] as? [String])
            times[1] = times[0]
            hourly["time"] = times
            answer["hourly"] = hourly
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
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()

            func execute() async throws {
                _ = try await sut.hourlyAirQuality(
                    at: Coordinate(latitude: 39.74, longitude: -104.99),
                    in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
                ).execute()
            }

            await #expect(throws: AirQualityHistoryError.malformedResponse) { try await execute() }
        }
    }

    // A mocked client, whose request waits on a gate nothing opens until it is cancelled.
    @Test func anAirQualityRequestCancelledBeforeItsAnswerThrowsCancellationError() async throws {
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
            Container.airQualityHistoryService.useProduction()
            let sut = Container.airQualityHistoryService()
            let work = sut.hourlyAirQuality(
                at: Coordinate(latitude: 39.74, longitude: -104.99),
                in: DateInterval(start: Date(timeIntervalSince1970: 1_797_206_400), duration: 3_600)
            )
            let request = Task { try await work.execute() }
            try await sent.execute()

            request.cancel()

            await #expect(throws: CancellationError.self) { try await request.value }
        }
    }
}

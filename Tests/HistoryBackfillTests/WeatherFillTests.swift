import Afluent
import AirQualityHistory
import BarometerService
import DependencyInjection
import Foundation
import HistoryBackfill
import LocationService
import Logging
import Mockable
import PressureHistory
import RESTServiceURLSession
import Testing
import URLMacro
import WeatherHistory

// The real fill and history store (in memory), over a mocked location service and mocked weather and
// air quality sources, or the real services over mocked HTTP transports. `now` is 2026-12-16T15:20Z
// (1_797_434_400); 13:00 that day is 1_797_426_000.
@Suite(.timeLimit(.minutes(1)))
struct WeatherFillTests {
    @Test func theFirstFillAsksForNinetyDaysOfWeatherAndAirAtTheLastKnownLocationAndKeepsEveryValueOfEachHour() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(
                    #"""
                    {"hourly_units":{"time":"iso8601","pressure_msl":"hPa","temperature_2m":"°C","relative_humidity_2m":"%","dew_point_2m":"°C",
                    "apparent_temperature":"°C","precipitation":"mm","cloud_cover":"%","wind_speed_10m":"km/h","wind_gusts_10m":"km/h"},
                    "hourly":{"time":["2026-12-16T13:00","2026-12-16T14:00"],"pressure_msl":[1009.5,1008.8],
                    "temperature_2m":[3.1,2.4],"relative_humidity_2m":[64,70],"dew_point_2m":[-3.2,-2.6],
                    "apparent_temperature":[0.2,-0.9],"precipitation":[0.0,0.2],"cloud_cover":[100,95],
                    "wind_speed_10m":[12.6,14.0],"wind_gusts_10m":[28.4,null]}}
                    """#.utf8
                ),
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            let airTransport = MockRESTServiceTransport()
            given(airTransport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(
                    #"""
                    {"hourly_units":{"time":"iso8601","pm2_5":"μg/m³","pm10":"μg/m³","ozone":"μg/m³","nitrogen_dioxide":"μg/m³",
                    "us_aqi":"USAQI","alder_pollen":"grains/m³","birch_pollen":"grains/m³","grass_pollen":"grains/m³",
                    "mugwort_pollen":"grains/m³","olive_pollen":"grains/m³","ragweed_pollen":"grains/m³"},
                    "hourly":{"time":["2026-12-16T13:00","2026-12-16T14:00"],"pm2_5":[8.4,6.6],"pm10":[9.1,7.2],
                    "ozone":[74.0,83.0],"nitrogen_dioxide":[13.7,7.1],"us_aqi":[42,40],"alder_pollen":[null,null],
                    "birch_pollen":[null,null],"grass_pollen":[null,null],"mugwort_pollen":[null,null],"olive_pollen":[null,null],
                    "ragweed_pollen":[null,null]}}
                    """#.utf8
                ),
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                url: #URL("https://air-quality-api.open-meteo.com/v1/air-quality")
            ))
            Container.airQualityHistoryTransport.register { airTransport }
            Container.airQualityHistoryService.useProduction()
            Container.pressureHistoryStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let location = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
            let expected = [
                PressureReading(
                    pressure: Measurement(value: 1_009.5, unit: .hectopascals),
                    timestamp: thirteen,
                    source: .weather,
                    location: location,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: 3.1, unit: .celsius),
                        relativeHumidity: 64,
                        dewPoint: Measurement(value: -3.2, unit: .celsius),
                        apparentTemperature: Measurement(value: 0.2, unit: .celsius),
                        windSpeed: Measurement(value: 12.6, unit: .kilometersPerHour),
                        windGusts: Measurement(value: 28.4, unit: .kilometersPerHour),
                        precipitation: Measurement(value: 0, unit: .millimeters),
                        cloudCover: 100
                    ),
                    airQuality: AirQuality(pm25: 8.4, pm10: 9.1, ozone: 74, nitrogenDioxide: 13.7, usAirQualityIndex: 42),
                    retrievedAt: now
                ),
                PressureReading(
                    pressure: Measurement(value: 1_008.8, unit: .hectopascals),
                    timestamp: thirteen.addingTimeInterval(3_600),
                    source: .weather,
                    location: location,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: 2.4, unit: .celsius),
                        relativeHumidity: 70,
                        dewPoint: Measurement(value: -2.6, unit: .celsius),
                        apparentTemperature: Measurement(value: -0.9, unit: .celsius),
                        windSpeed: Measurement(value: 14, unit: .kilometersPerHour),
                        windGusts: nil,
                        precipitation: Measurement(value: 0.2, unit: .millimeters),
                        cloudCover: 95
                    ),
                    airQuality: AirQuality(pm25: 6.6, pm10: 7.2, ozone: 83, nitrogenDioxide: 7.1, usAirQualityIndex: 40),
                    retrievedAt: now
                )
            ]
            // 90 days before now is 2026-09-17T15:20Z; its first hour starts at 16:00.
            let expectedPath = "/v1/forecast?latitude=39.74&longitude=-104.99"
                + "&hourly=pressure_msl,temperature_2m,relative_humidity_2m,dew_point_2m,apparent_temperature,"
                + "precipitation,cloud_cover,wind_speed_10m,wind_gusts_10m"
                + "&temperature_unit=celsius&wind_speed_unit=kmh&precipitation_unit=mm"
                + "&timezone=GMT&start_date=2026-09-17&end_date=2026-12-16"
            let expectedAirPath = "/v1/air-quality?latitude=39.74&longitude=-104.99"
                + "&hourly=pm2_5,pm10,ozone,nitrogen_dioxide,us_aqi,alder_pollen,birch_pollen,grass_pollen,mugwort_pollen,"
                + "olive_pollen,ragweed_pollen&timezone=GMT&start_date=2026-09-17&end_date=2026-12-16"
            let expectedResult = WeatherFillResult.filled(hours: 2)
            let sut = Container.weatherFill()

            let actualResult = try await sut.fill(until: now).execute()

            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now)
            ).execute()
            #expect(actualResult == expectedResult)
            #expect(actual == expected)
            verify(transport).send(.matching { $0.authority == "api.open-meteo.com" && $0.path == expectedPath }, body: .any).called(.once)
            verify(airTransport)
                .send(.matching { $0.authority == "air-quality-api.open-meteo.com" && $0.path == expectedAirPath }, body: .any)
                .called(.once)
        }
    }

    @Test func withNoLocationKnownNothingIsAskedOrKept() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { nil }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.pressureHistoryStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expectedResult = WeatherFillResult.noLocation
            let expected: [PressureReading] = []
            let sut = Container.weatherFill()

            let actualResult = try await sut.fill(until: now).execute()

            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now)
            ).execute()
            #expect(actualResult == expectedResult)
            #expect(actual == expected)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.never)
        }
    }

    // Every hour of the last two days is held but 13:00 and 14:00 today. The answer holds 12:00 and
    // 15:00 too, which are held, and the service drops 15:00 as outside the hours asked for.
    @Test func onlyTheHoursTheHistoryLacksAreAskedForAndKept() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let location = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
            let held = (0 ..< 48).map { thirteen.addingTimeInterval(Double(2 - $0) * 3_600) }
                .filter { $0 != thirteen && $0 != thirteen.addingTimeInterval(3_600) }
                .map { PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: $0,
                    source: .weather,
                    location: location,
                    conditions: WeatherConditions(),
                    airQuality: AirQuality()
                ) }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(
                    #"""
                    {"hourly_units":{"time":"iso8601","pressure_msl":"hPa","temperature_2m":"°C","relative_humidity_2m":"%","dew_point_2m":"°C",
                    "apparent_temperature":"°C","precipitation":"mm","cloud_cover":"%","wind_speed_10m":"km/h","wind_gusts_10m":"km/h"},
                    "hourly":{"time":["2026-12-16T12:00","2026-12-16T13:00","2026-12-16T14:00","2026-12-16T15:00"],
                    "pressure_msl":[1010.1,1009.5,1008.8,1008.0],
                    "temperature_2m":[null,null,null,null],
                    "relative_humidity_2m":[null,null,null,null],
                    "dew_point_2m":[null,null,null,null],
                    "apparent_temperature":[null,null,null,null],
                    "precipitation":[null,null,null,null],
                    "cloud_cover":[null,null,null,null],
                    "wind_speed_10m":[null,null,null,null],
                    "wind_gusts_10m":[null,null,null,null]}}
                    """#.utf8
                ),
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expectedNew = [
                PressureReading(
                    pressure: Measurement(value: 1_009.5, unit: .hectopascals),
                    timestamp: thirteen,
                    source: .weather,
                    location: location,
                    conditions: WeatherConditions(),
                    airQuality: AirQuality(),
                    retrievedAt: now
                ),
                PressureReading(
                    pressure: Measurement(value: 1_008.8, unit: .hectopascals),
                    timestamp: thirteen.addingTimeInterval(3_600),
                    source: .weather,
                    location: location,
                    conditions: WeatherConditions(),
                    airQuality: AirQuality(),
                    retrievedAt: now
                )
            ]
            let expectedPath = "/v1/forecast?latitude=39.74&longitude=-104.99"
                + "&hourly=pressure_msl,temperature_2m,relative_humidity_2m,dew_point_2m,apparent_temperature,"
                + "precipitation,cloud_cover,wind_speed_10m,wind_gusts_10m"
                + "&temperature_unit=celsius&wind_speed_unit=kmh&precipitation_unit=mm"
                + "&timezone=GMT&start_date=2026-12-16&end_date=2026-12-16"
            let expectedResult = WeatherFillResult.filled(hours: 2)
            let sut = Container.weatherFill()

            let actualResult = try await sut.fill(until: now).execute()

            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-3 * 86_400), end: now)
            ).execute()
            #expect(actualResult == expectedResult)
            #expect(actual.count == held.count + expectedNew.count)
            #expect(actual.filter { $0.pressure.converted(to: .hectopascals).value < 1_010 } == expectedNew)
            verify(transport).send(.matching { $0.path == expectedPath }, body: .any).called(.once)
        }
    }

    // A barometer reading every hour of the last two days, each with conditions as a weather
    // reading has: none of them is the hour's weather reading, so the fill is the first one and goes
    // back 90 days.
    @Test func barometerReadingsNeverCountAsTheHoursWeatherReading() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let barometer = (0 ..< 48).map {
                PressureReading(
                    pressure: Measurement(value: 840, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-Double($0) * 3_600),
                    source: .barometer,
                    conditions: WeatherConditions(),
                    airQuality: AirQuality()
                )
            }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(barometer).execute()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            // The first hour start after 2026-09-17T15:20Z, to the end of 15:00 today.
            let expected = DateInterval(start: Date(timeIntervalSince1970: 1_789_660_800), end: Date(timeIntervalSince1970: 1_797_436_800))
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: now).execute()

            verify(weatherHistory).hourlyWeather(at: .any, in: .value(expected), from: .value(.forecast)).called(.once)
        }
    }

    // The newest weather reading is from 06:00 on 2026-12-10, before the last two days: the fill
    // starts the hour after it.
    @Test func afterATimeAwayTheFillGoesBackToTheNewestWeatherReading() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            // 2026-12-10T06:00Z.
            let newest = Date(timeIntervalSince1970: 1_796_882_400)
            let older = [
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: newest.addingTimeInterval(-86_400),
                    source: .weather,
                    conditions: WeatherConditions(),
                    airQuality: AirQuality()
                ),
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: newest,
                    source: .weather,
                    conditions: WeatherConditions(),
                    airQuality: AirQuality()
                )
            ]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(older).execute()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = DateInterval(start: newest.addingTimeInterval(3_600), end: Date(timeIntervalSince1970: 1_797_436_800))
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: now).execute()

            verify(weatherHistory).hourlyWeather(at: .any, in: .value(expected), from: .value(.forecast)).called(.once)
        }
    }

    @Test func withEveryHourHeldNothingIsAskedFor() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            // 15:00 today, back over every hour of the last two days and one more.
            let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
            let held = (0 ... 48).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: fifteen.addingTimeInterval(-Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(),
                    airQuality: AirQuality()
                )
            }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = WeatherFillResult.filled(hours: 0)
            let sut = Container.weatherFill()

            let actual = try await sut.fill(until: now).execute()

            #expect(actual == expected)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.never)
        }
    }

    @Test func theReadingsKeptGoToTheFeedOfStoredWeatherReadings() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let fetched = [PressureReading(pressure: Measurement(value: 1_009.5, unit: .hectopascals), timestamp: thirteen, source: .weather)]
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask { fetched }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.pressureHistoryStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let subscription = Container.storedWeatherReadings().subscription()
            // The air quality source answers with no hour, so the hour carries an empty air quality.
            let expected = [PressureReading(
                pressure: Measurement(value: 1_009.5, unit: .hectopascals),
                timestamp: thirteen,
                source: .weather,
                airQuality: AirQuality(),
                retrievedAt: now
            )]
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: now).execute()

            let actual = try await subscription.next()
            #expect(actual == expected)
        }
    }

    // What the history holds afterwards is what it held before: one weather reading from 6 days
    // ago, so the fill asks for every hour since.
    @Test(arguments: [TransportFailure.notSent, .timedOut, .connectionLost, .other])
    func aFillWhoseRequestGetsNoAnswerKeepsNothingAndThrowsTransportFailed(failure: TransportFailure) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let before = [
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_796_882_400),
                    source: .weather
                )
            ]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(before).execute()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willThrow(failure)
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = before
            let sut = Container.weatherFill()

            func execute() async throws {
                _ = try await sut.fill(until: now).execute()
            }

            await #expect(throws: WeatherHistoryError.transportFailed) { try await execute() }
            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now)
            ).execute()
            #expect(actual == expected)
        }
    }

    @Test(arguments: [
        (HTTPResponse.Status.badRequest, WeatherHistoryError.rejected),
        (.tooManyRequests, .unavailable),
        (.internalServerError, .unavailable),
        (.serviceUnavailable, .unavailable)
    ])
    func aFillTheSourceRefusesOrFailsKeepsNothingAndThrowsWhy(status: HTTPResponse.Status, expectedError: WeatherHistoryError) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let before = [
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_796_882_400),
                    source: .weather
                )
            ]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(before).execute()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(#"{"error":true,"reason":"Try again later"}"#.utf8),
                response: HTTPResponse(status: status, headerFields: [.contentType: "application/json"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = before
            let sut = Container.weatherFill()

            func execute() async throws {
                _ = try await sut.fill(until: now).execute()
            }

            await #expect(throws: expectedError) { try await execute() }
            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now)
            ).execute()
            #expect(actual == expected)
        }
    }

    @Test func aFillWhoseAnswerIsMalformedKeepsNothingAndThrowsMalformedResponse() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let before = [
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_796_882_400),
                    source: .weather
                )
            ]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(before).execute()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let transport = MockRESTServiceTransport()
            given(transport).send(.any, body: .any).willReturn(RESTServiceResponse(
                data: Data(#"{"hourly":{"time":["2026-12-16T13:00"]}}"#.utf8),
                response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                url: #URL("https://api.open-meteo.com/v1/forecast")
            ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = before
            let sut = Container.weatherFill()

            func execute() async throws {
                _ = try await sut.fill(until: now).execute()
            }

            await #expect(throws: WeatherHistoryError.malformedResponse) { try await execute() }
            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now)
            ).execute()
            #expect(actual == expected)
        }
    }

    // The first fill finds the device offline; the next, later, asks for the same hours and keeps
    // them.
    @Test func aFailedFillIsMadeGoodByTheNextOne() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let transport = MockRESTServiceTransport()
            given(transport)
                .send(.any, body: .any).willThrow(TransportFailure.notSent)
                .send(.any, body: .any).willReturn(RESTServiceResponse(
                    data: Data(
                        #"""
                        {"hourly_units":{"time":"iso8601","pressure_msl":"hPa","temperature_2m":"°C",
                        "relative_humidity_2m":"%","dew_point_2m":"°C","apparent_temperature":"°C","precipitation":"mm",
                        "cloud_cover":"%","wind_speed_10m":"km/h","wind_gusts_10m":"km/h"},
                        "hourly":{"time":["2026-12-16T13:00"],"pressure_msl":[1009.5],
                        "temperature_2m":[null],"relative_humidity_2m":[null],"dew_point_2m":[null],"apparent_temperature":[null],
                        "precipitation":[null],"cloud_cover":[null],"wind_speed_10m":[null],"wind_gusts_10m":[null]}}
                        """#.utf8
                    ),
                    response: HTTPResponse(status: .ok, headerFields: [.contentType: "application/json"]),
                    url: #URL("https://api.open-meteo.com/v1/forecast")
                ))
            Container.weatherHistoryTransport.register { transport }
            Container.RESTService.useProduction()
            Container.RESTServiceLogger.register { Logger(label: "RESTService", factory: SwiftLogNoOpLogHandler.init) }
            Container.weatherHistoryService.useProduction()
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.pressureHistoryStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = [
                PressureReading(
                    pressure: Measurement(value: 1_009.5, unit: .hectopascals),
                    timestamp: thirteen,
                    source: .weather,
                    location: BarometerService::Coordinate(latitude: 39.74, longitude: -104.99),
                    conditions: WeatherConditions(),
                    airQuality: AirQuality(),
                    retrievedAt: now.addingTimeInterval(60)
                )
            ]
            let sut = Container.weatherFill()
            _ = try? await sut.fill(until: now).execute()

            _ = try await sut.fill(until: now.addingTimeInterval(60)).execute()

            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now)
            ).execute()
            #expect(actual == expected)
            verify(transport).send(.any, body: .any).called(2)
        }
    }

    @Test func aFillThatCannotWriteTheHistoryThrowsWhyAndTellsTheFeedNothing() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let historyStore = MockPressureHistoryStore()
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
            given(historyStore).append(.any).willProduce { _ in DeferredTask { throw PressureHistoryError.cannotSave }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { historyStore }
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask { [
                    PressureReading(pressure: Measurement(value: 1_009.5, unit: .hectopascals), timestamp: thirteen, source: .weather)
                ] }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let subscription = Container.storedWeatherReadings().subscription()
            let marker = [PressureReading(pressure: Measurement(value: 1, unit: .hectopascals), timestamp: now, source: .weather)]
            let sut = Container.weatherFill()

            func execute() async throws {
                _ = try await sut.fill(until: now).execute()
            }

            await #expect(throws: PressureHistoryError.cannotSave) { try await execute() }
            // The feed's next readings are the ones sent after the failure, not the fill's.
            Container.storedWeatherReadings().send(marker)
            let actual = try await subscription.next()
            #expect(actual == marker)
        }
    }

    @Test func aFillThatCannotReadTheHistoryAsksNothingAndThrowsWhy() async throws {
        await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let historyStore = MockPressureHistoryStore()
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask<[
                PressureReading
            ]> { throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { historyStore }
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let sut = Container.weatherFill()

            func execute() async throws {
                _ = try await sut.fill(until: now).execute()
            }

            await #expect(throws: PressureHistoryError.cannotFetch) { try await execute() }
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.never)
            verify(historyStore).append(.any).called(.never)
        }
    }

    // The weather source waits on a gate the test opens once the second fill is asked for, while the
    // first waits on it.
    @Test func aFillAskedForWhileAnotherRunsSharesItsWorkAndItsResult() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let asked = SingleValueSubject<Void>()
            let answer = SingleValueSubject<[PressureReading]>()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask {
                    try? asked.send()
                    return try await answer.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.pressureHistoryStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = WeatherFillResult.filled(hours: 1)
            let sut = Container.weatherFill()
            async let firstResult = sut.fill(until: now).execute()
            try await asked.execute()
            let second = sut.fill(until: now.addingTimeInterval(1))
            async let secondResult = second.execute()

            try answer.send([PressureReading(pressure: Measurement(value: 1_009.5, unit: .hectopascals), timestamp: thirteen, source: .weather)])

            let actual = try await [firstResult, secondResult]
            let kept = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-86_400), end: now)
            ).execute()
            #expect(actual == [expected, expected])
            #expect(kept.count == 1)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.once)
        }
    }

    @Test func aFillCancelledWhileTheSourceAnswersKeepsNothing() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let asked = SingleValueSubject<Void>()
            let answer = SingleValueSubject<[PressureReading]>()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask {
                    try? asked.send()
                    return try await answer.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.pressureHistoryStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected: [PressureReading] = []
            let sut = Container.weatherFill()
            let work = sut.fill(until: now)
            let fill = Task { try await work.execute() }
            try await asked.execute()

            fill.cancel()

            await #expect(throws: CancellationError.self) { try await fill.value }
            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now)
            ).execute()
            #expect(actual == expected)
        }
    }

    // The first fill's task is cancelled before it executes the fill, so it never starts; the next
    // fill runs the work as if the first had never been asked for.
    @Test func aFillExecutedByATaskAlreadyCancelledLeavesTheNextOneToRun() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask { [
                    PressureReading(pressure: Measurement(value: 1_009.5, unit: .hectopascals), timestamp: thirteen, source: .weather)
                ] }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.pressureHistoryStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = WeatherFillResult.filled(hours: 1)
            let sut = Container.weatherFill()
            let cancelled = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return try await sut.fill(until: now).execute()
            }
            await #expect(throws: CancellationError.self) { try await cancelled.value }

            let actual = try await sut.fill(until: now.addingTimeInterval(60)).execute()

            #expect(actual == expected)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.once)
        }
    }

    // The save waits on a gate the test opens once it has cancelled the fill.
    @Test func aFillCancelledWhileItStoresFinishesStoringAndTellsTheFeed() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let fetched = [PressureReading(pressure: Measurement(value: 1_009.5, unit: .hectopascals), timestamp: thirteen, source: .weather)]
            let saving = SingleValueSubject<Void>()
            let saved = SingleValueSubject<Void>()
            let historyStore = MockPressureHistoryStore()
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
            given(historyStore).append(.any).willProduce { _ in
                DeferredTask {
                    try? saving.send()
                    try await saved.execute()
                }
                .eraseToAnyUnitOfWork()
            }
            Container.pressureHistoryStore.register { historyStore }
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask { fetched }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let subscription = Container.storedWeatherReadings().subscription()
            let marker = [PressureReading(pressure: Measurement(value: 1, unit: .hectopascals), timestamp: now, source: .weather)]
            // The air quality source answers with no hour, so the hour carries an empty air quality.
            let expected = [PressureReading(
                pressure: Measurement(value: 1_009.5, unit: .hectopascals),
                timestamp: thirteen,
                source: .weather,
                airQuality: AirQuality(),
                retrievedAt: now
            )]
            let sut = Container.weatherFill()
            let fill = Task { try await sut.fill(until: now).execute() }
            try await saving.execute()

            fill.cancel()
            try? saved.send()

            await #expect(throws: CancellationError.self) { try await fill.value }
            // The marker, sent after the fill ended, comes second when the fill told the feed.
            Container.storedWeatherReadings().send(marker)
            let actual = try await subscription.next()
            #expect(actual == expected)
        }
    }

    // The first fill is asked for while the second runs, so it shares that run, and executed only
    // after the run has ended and a third fill has started another, whose source waits on a gate.
    // Its end must leave the third's run for the fourth to share.
    @Test func aFillExecutedAfterItsRunEndedLeavesTheRunInFlightToBeShared() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let asked = SingleValueSubject<Void>()
            let answer = SingleValueSubject<[PressureReading]>()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory)
                .hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                    DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork()
                }
                .hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                    DeferredTask {
                        try? asked.send()
                        return try await answer.execute()
                    }
                    .eraseToAnyUnitOfWork()
                }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.pressureHistoryStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let sut = Container.weatherFill()
            let late = sut.fill(until: now)
            _ = try await sut.fill(until: now).execute()
            let third = sut.fill(until: now)
            async let thirdResult = third.execute()
            try await asked.execute()
            _ = try await late.execute()

            let fourth = sut.fill(until: now)
            async let fourthResult = fourth.execute()
            try answer.send([])

            _ = try await [thirdResult, fourthResult]
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(2)
        }
    }
}

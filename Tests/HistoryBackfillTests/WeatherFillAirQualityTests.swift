import Afluent
import AirQualityHistory
import BarometerService
import DependencyInjection
import Foundation
import HistoryBackfill
import LocationService
import Mockable
import PressureHistory
import Testing
import WeatherHistory

// The air quality the fill stores with the weather: the real fill and history store (in memory),
// over mocked weather and air quality sources and location. `now` is 2026-12-16T15:20Z
// (1_797_434_400); 13:00 that day is 1_797_426_000.
@Suite(.timeLimit(.minutes(1)))
struct WeatherFillAirQualityTests {
    // A weather reading with its conditions but no air quality every hour of the last two days, and
    // one 30 days back: each counts as the hour's weather reading, so the weather source isn't asked,
    // and the air quality source is asked once for the 90 days. Each hour gets one reading more,
    // carrying its air, and compaction keeps that one alone.
    @Test func weatherHoursKeptWithoutAirQualityGetItFromOneRequestForNinetyDaysAndCompactToOneReadingAnHour() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let lastTwoDays: [TimeInterval] = (0 ..< 48).map { 1_797_433_200 - Double($0) * 3_600 }
            let thirtyDaysBack: TimeInterval = 1_797_433_200 - 30 * 86_400
            let withoutAirQuality = (lastTwoDays + [thirtyDaysBack]).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: $0),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50)
                )
            }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(withoutAirQuality).execute()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, interval in
                DeferredTask {
                    stride(from: interval.start.timeIntervalSince1970, to: interval.end.timeIntervalSince1970, by: 3_600).map {
                        AirQualityReading(timestamp: Date(timeIntervalSince1970: $0), airQuality: AirQuality(usAirQualityIndex: 40))
                    }
                }
                .eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            // The first hour start after 2026-09-17T15:20Z, to the end of 15:00 today.
            let expectedInterval = DateInterval(start: Date(timeIntervalSince1970: 1_789_660_800), end: Date(timeIntervalSince1970: 1_797_436_800))
            let expectedLocation = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
            let expectedResult = WeatherFillResult.filled(hours: 49)
            let expected = withoutAirQuality.map {
                PressureReading(
                    pressure: $0.pressure,
                    timestamp: $0.timestamp,
                    source: .weather,
                    conditions: $0.conditions,
                    airQuality: AirQuality(usAirQualityIndex: 40)
                )
            }
            .sorted { $0.timestamp < $1.timestamp }
            let sut = Container.weatherFill()

            let actualResult = try await sut.fill(until: now).execute()

            _ = try await Container.pressureHistoryStore().compact(now: now).execute()
            let actual = try await Container.pressureHistoryStore().readings(in: DateInterval(start: now.addingTimeInterval(-91 * 86_400), end: now))
                .execute()
            #expect(actualResult == expectedResult)
            #expect(actual.sorted { $0.timestamp < $1.timestamp } == expected)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.never)
            verify(airQualityHistory).hourlyAirQuality(at: .value(expectedLocation), in: .value(expectedInterval)).called(.once)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .any).called(.once)
        }
    }

    // Air quality without the conditions doesn't make an hour held either: the fill goes back 90
    // days for the conditions.
    @Test func weatherHoursKeptWithAirQualityButNoConditionsAreAskedForAgainNinetyDaysBack() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let withoutConditions = (0 ..< 48).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_433_200 - Double($0) * 3_600),
                    source: .weather,
                    airQuality: AirQuality(usAirQualityIndex: 40)
                )
            }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(withoutConditions).execute()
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

    // 13:00 and 14:00 missing; the air quality source answers 12:00, which the weather has no new
    // reading for, 13:00, and 14:00 with no value at all. Each new weather reading takes its hour's
    // air, 14:00 an empty one, and 12:00's air makes no reading.
    @Test func eachWeatherReadingStoredCarriesItsHoursAirAndAnHourWithNoValueCarriesAnEmptyOne() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let held = (0 ..< 48).map { thirteen.addingTimeInterval(Double(2 - $0) * 3_600) }
                .filter { $0 != thirteen && $0 != thirteen.addingTimeInterval(3_600) }
                .map {
                    PressureReading(
                        pressure: Measurement(value: 1_012, unit: .hectopascals),
                        timestamp: $0,
                        source: .weather,
                        conditions: WeatherConditions(),
                        airQuality: AirQuality()
                    )
                }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
            let weather = [thirteen, thirteen.addingTimeInterval(3_600)].map {
                PressureReading(
                    pressure: Measurement(value: 1_009, unit: .hectopascals),
                    timestamp: $0,
                    source: .weather,
                    conditions: WeatherConditions(cloudCover: 90)
                )
            }
            let air = [
                AirQualityReading(timestamp: thirteen.addingTimeInterval(-3_600), airQuality: AirQuality(usAirQualityIndex: 30)),
                AirQualityReading(timestamp: thirteen, airQuality: AirQuality(pm25: 8.4, usAirQualityIndex: 42)),
                AirQualityReading(timestamp: thirteen.addingTimeInterval(3_600), airQuality: AirQuality())
            ]
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask { weather }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { air }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expectedResult = WeatherFillResult.filled(hours: 2)
            let expected = [
                PressureReading(
                    pressure: Measurement(value: 1_009, unit: .hectopascals),
                    timestamp: thirteen,
                    source: .weather,
                    conditions: WeatherConditions(cloudCover: 90),
                    airQuality: AirQuality(pm25: 8.4, usAirQualityIndex: 42),
                    retrievedAt: now
                ),
                PressureReading(
                    pressure: Measurement(value: 1_009, unit: .hectopascals),
                    timestamp: thirteen.addingTimeInterval(3_600),
                    source: .weather,
                    conditions: WeatherConditions(cloudCover: 90),
                    airQuality: AirQuality(),
                    retrievedAt: now
                )
            ]
            let sut = Container.weatherFill()

            let actualResult = try await sut.fill(until: now).execute()

            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: thirteen, end: thirteen.addingTimeInterval(2 * 3_600 - 1))
            ).execute()
            #expect(actualResult == expectedResult)
            #expect(actual == expected)
        }
    }

    // As the test above, the weather source giving the ground's height: the reading kept with its
    // air keeps the height too.
    @Test func eachWeatherReadingStoredWithItsAirKeepsTheGroundsHeightTheWeatherGave() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let held = (0 ..< 48).map { thirteen.addingTimeInterval(Double(2 - $0) * 3_600) }
                .filter { $0 != thirteen && $0 != thirteen.addingTimeInterval(3_600) }
                .map {
                    PressureReading(
                        pressure: Measurement(value: 1_012, unit: .hectopascals),
                        timestamp: $0,
                        source: .weather,
                        conditions: WeatherConditions(),
                        airQuality: AirQuality()
                    )
                }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
            let weather = [thirteen, thirteen.addingTimeInterval(3_600)].map {
                PressureReading(
                    pressure: Measurement(value: 1_009, unit: .hectopascals),
                    timestamp: $0,
                    source: .weather,
                    conditions: WeatherConditions(cloudCover: 90),
                    elevation: Measurement(value: 1_597, unit: .meters)
                )
            }
            let air = [
                AirQualityReading(timestamp: thirteen.addingTimeInterval(-3_600), airQuality: AirQuality(usAirQualityIndex: 30)),
                AirQualityReading(timestamp: thirteen, airQuality: AirQuality(pm25: 8.4, usAirQualityIndex: 42)),
                AirQualityReading(timestamp: thirteen.addingTimeInterval(3_600), airQuality: AirQuality())
            ]
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask { weather }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { air }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expectedResult = WeatherFillResult.filled(hours: 2)
            let expected = [
                PressureReading(
                    pressure: Measurement(value: 1_009, unit: .hectopascals),
                    timestamp: thirteen,
                    source: .weather,
                    conditions: WeatherConditions(cloudCover: 90),
                    airQuality: AirQuality(pm25: 8.4, usAirQualityIndex: 42),
                    elevation: Measurement(value: 1_597, unit: .meters),
                    retrievedAt: now
                ),
                PressureReading(
                    pressure: Measurement(value: 1_009, unit: .hectopascals),
                    timestamp: thirteen.addingTimeInterval(3_600),
                    source: .weather,
                    conditions: WeatherConditions(cloudCover: 90),
                    airQuality: AirQuality(),
                    elevation: Measurement(value: 1_597, unit: .meters),
                    retrievedAt: now
                )
            ]
            let sut = Container.weatherFill()

            let actualResult = try await sut.fill(until: now).execute()

            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: thirteen, end: thirteen.addingTimeInterval(2 * 3_600 - 1))
            ).execute()
            #expect(actualResult == expectedResult)
            #expect(actual == expected)
        }
    }

    // The air quality source fails every way it can, at every fill. The first fill keeps the weather
    // of 13:00 and 14:00 all the same, without air quality; the next two ask the weather source for
    // nothing, as they hold both hours' weather, and ask the air quality source once each for the two
    // hours alone, storing nothing.
    @Test(arguments: [
        AirQualityHistoryError.transportFailed, .rejected, .unavailable, .malformedResponse
    ])
    func whileTheAirQualitySourceFailsEachFillAsksItOnceForTheHoursWithoutItAndTheWeatherIsNotAskedForAgain(
        error: AirQualityHistoryError
    ) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let held = (0 ..< 48).map { thirteen.addingTimeInterval(Double(2 - $0) * 3_600) }
                .filter { $0 != thirteen && $0 != thirteen.addingTimeInterval(3_600) }
                .map {
                    PressureReading(
                        pressure: Measurement(value: 1_012, unit: .hectopascals),
                        timestamp: $0,
                        source: .weather,
                        conditions: WeatherConditions(),
                        airQuality: AirQuality()
                    )
                }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
            let weather = [thirteen, thirteen.addingTimeInterval(3_600)].map {
                PressureReading(
                    pressure: Measurement(value: 1_009, unit: .hectopascals),
                    timestamp: $0,
                    source: .weather,
                    conditions: WeatherConditions(cloudCover: 90)
                )
            }
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask { weather }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask<[AirQualityReading]> { throw error }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expectedResults = [WeatherFillResult.filled(hours: 2), .filled(hours: 0), .filled(hours: 0)]
            let expected = weather.map {
                PressureReading(pressure: $0.pressure, timestamp: $0.timestamp, source: .weather, conditions: $0.conditions, retrievedAt: now)
            }
            let expectedHours = DateInterval(start: thirteen, end: thirteen.addingTimeInterval(2 * 3_600))
            let sut = Container.weatherFill()

            var actualResults: [WeatherFillResult] = []
            for minute in 0 ..< 3 {
                actualResults.append(try await sut.fill(until: now.addingTimeInterval(Double(minute) * 60)).execute())
            }

            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: thirteen, end: thirteen.addingTimeInterval(2 * 3_600 - 1))
            ).execute()
            #expect(actualResults == expectedResults)
            #expect(actual == expected)
            verify(weatherHistory).hourlyWeather(at: .any, in: .value(expectedHours), from: .any).called(.once)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.once)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .value(expectedHours)).called(3)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .any).called(3)
        }
    }

    // 13:00's air quality answered with no value at all, as the source answers a place it models
    // nothing for: the hour counts as held, so the next fill asks for nothing.
    @Test func anHourStoredWithAnEmptyAirQualityIsNotAskedForAgain() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let held = (0 ..< 48).map { thirteen.addingTimeInterval(Double(2 - $0) * 3_600) }
                .filter { $0 != thirteen }
                .map {
                    PressureReading(
                        pressure: Measurement(value: 1_012, unit: .hectopascals),
                        timestamp: $0,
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
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask {
                    [PressureReading(
                        pressure: Measurement(value: 1_009, unit: .hectopascals),
                        timestamp: thirteen,
                        source: .weather,
                        conditions: WeatherConditions()
                    )]
                }
                .eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading(timestamp: thirteen, airQuality: AirQuality())] }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expectedNextResult = WeatherFillResult.filled(hours: 0)
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: now).execute()
            let actualNextResult = try await sut.fill(until: now.addingTimeInterval(60)).execute()

            #expect(actualNextResult == expectedNextResult)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.once)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .any).called(.once)
        }
    }

    // An answer missing 14:00 altogether keeps 14:00's weather with an empty air quality, so the next
    // fill asks neither source for anything.
    @Test func anHourTheAirQualityAnswerLeavesOutIsStoredWithAnEmptyAirQualityAndNotAskedForAgain() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let held = (0 ..< 48).map { thirteen.addingTimeInterval(Double(2 - $0) * 3_600) }
                .filter { $0 != thirteen && $0 != thirteen.addingTimeInterval(3_600) }
                .map {
                    PressureReading(
                        pressure: Measurement(value: 1_012, unit: .hectopascals),
                        timestamp: $0,
                        source: .weather,
                        conditions: WeatherConditions(),
                        airQuality: AirQuality()
                    )
                }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
            let weather = [thirteen, thirteen.addingTimeInterval(3_600)].map {
                PressureReading(
                    pressure: Measurement(value: 1_009, unit: .hectopascals),
                    timestamp: $0,
                    source: .weather,
                    conditions: WeatherConditions()
                )
            }
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask { weather }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading(timestamp: thirteen, airQuality: AirQuality(usAirQualityIndex: 42))] }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected: [AirQuality?] = [AirQuality(usAirQualityIndex: 42), AirQuality()]
            let expectedNextResult = WeatherFillResult.filled(hours: 0)
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: now).execute()
            let actualNextResult = try await sut.fill(until: now.addingTimeInterval(60)).execute()

            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: thirteen, end: thirteen.addingTimeInterval(2 * 3_600 - 1))
            ).execute()
            #expect(actual.map(\.airQuality) == expected)
            #expect(actualNextResult == expectedNextResult)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.once)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .any).called(.once)
        }
    }

    // The fill is cancelled while the air quality source answers, after the weather has: nothing is
    // kept, and the fill throws CancellationError rather than going on without the air.
    @Test func aFillCancelledWhileTheAirQualitySourceAnswersKeepsNothing() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let asked = SingleValueSubject<Void>()
            let answer = SingleValueSubject<[AirQualityReading]>()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask {
                    [PressureReading(
                        pressure: Measurement(value: 1_009, unit: .hectopascals),
                        timestamp: thirteen,
                        source: .weather,
                        conditions: WeatherConditions()
                    )]
                }
                .eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask {
                    try? asked.send()
                    return try await answer.execute()
                }
                .eraseToAnyUnitOfWork()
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

    // The weather source fails while the air quality source answers: the fill throws the weather's
    // error and keeps nothing, the air included.
    @Test func whenTheWeatherSourceFailsTheFillThrowsItsErrorAndKeepsNothingThoughTheAirAnswered() async throws {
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
                DeferredTask<[PressureReading]> { throw WeatherHistoryError.unavailable }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading(timestamp: thirteen, airQuality: AirQuality(usAirQualityIndex: 42))] }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.pressureHistoryStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected: [PressureReading] = []
            let sut = Container.weatherFill()

            func execute() async throws {
                _ = try await sut.fill(until: now).execute()
            }

            await #expect(throws: WeatherHistoryError.unavailable) { try await execute() }
            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now)
            ).execute()
            #expect(actual == expected)
        }
    }
}

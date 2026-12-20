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

// The hours the fill asks the air quality source about on their own: those it holds the weather of
// without the air. The real fill over mocked sources and location, and the real history store (in
// memory) unless a test must see what is read from it. `now` is 2026-12-16T15:20Z (1_797_434_400);
// 13:00 that day is 1_797_426_000.
@Suite(.timeLimit(.minutes(1)))
struct WeatherFillAirQualityGapsTests {
    // 12:00 and 14:00 hold the weather without the air, every other hour of the last two days both.
    // The weather source isn't asked; the air quality source is asked once, for 12:00 to 14:00, and
    // answers 12:00 and 13:00. 12:00 gets a reading with its air, 14:00 one with an empty air quality,
    // 13:00, which had its air already, none; compaction keeps one reading an hour, and the next
    // fill asks for nothing.
    @Test func hoursHeldWithoutAirQualityAreAskedForItAloneOnceAndCompactToOneReadingCarryingIt() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let hours = [thirteen.addingTimeInterval(-3_600), thirteen.addingTimeInterval(3_600)]
            let withAirQuality = (0 ..< 48).map { thirteen.addingTimeInterval(Double(2 - $0) * 3_600) }
                .filter { !hours.contains($0) }
                .map {
                    PressureReading(
                        pressure: Measurement(value: 1_012, unit: .hectopascals),
                        timestamp: $0,
                        source: .weather,
                        conditions: WeatherConditions(),
                        airQuality: AirQuality()
                    )
                }
            let withoutAirQuality = hours.map {
                PressureReading(
                    pressure: Measurement(value: 1_009, unit: .hectopascals),
                    timestamp: $0,
                    source: .weather,
                    location: BarometerService::Coordinate(latitude: 39.74, longitude: -104.99),
                    conditions: WeatherConditions(cloudCover: 90)
                )
            }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(withAirQuality + withoutAirQuality).execute()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask {
                    [
                        AirQualityReading(timestamp: thirteen.addingTimeInterval(-3_600), airQuality: AirQuality(pm25: 8.4, usAirQualityIndex: 42)),
                        AirQualityReading(timestamp: thirteen, airQuality: AirQuality(usAirQualityIndex: 30))
                    ]
                }
                .eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expectedResults = [WeatherFillResult.filled(hours: 2), .filled(hours: 0)]
            let expectedHours = DateInterval(start: thirteen.addingTimeInterval(-3_600), end: thirteen.addingTimeInterval(2 * 3_600))
            let added = zip(withoutAirQuality, [AirQuality(pm25: 8.4, usAirQualityIndex: 42), AirQuality()]).map { reading, airQuality in
                PressureReading(
                    pressure: reading.pressure,
                    timestamp: reading.timestamp,
                    source: .weather,
                    location: reading.location,
                    conditions: reading.conditions,
                    airQuality: airQuality
                )
            }
            let expected = [added[0], withAirQuality.first { $0.timestamp == thirteen }, added[1]]
            let sut = Container.weatherFill()

            let actualResults = [
                try await sut.fill(until: now).execute(),
                try await sut.fill(until: now.addingTimeInterval(60)).execute()
            ]

            _ = try await Container.pressureHistoryStore().compact(now: now).execute()
            let actual: [PressureReading?] = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: thirteen.addingTimeInterval(-3_600), end: thirteen.addingTimeInterval(2 * 3_600 - 1))
            ).execute()
            #expect(actualResults == expectedResults)
            #expect(actual == expected)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.never)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .value(expectedHours)).called(.once)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .any).called(.once)
        }
    }

    // The last two days hold the weather of every hour without the air, and the air quality source
    // keeps failing. Each fill asks it once, for the 90 days, and asks the weather source for
    // nothing; none reads the history before the last two days, which would be read only for the air
    // to put in it, nor writes to it.
    @Test func whileTheAirQualitySourceFailsAFillWhoseLastTwoDaysHoldNoAirAsksItOnceAndReadsAndWritesNothingMore() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let recentStart = now.addingTimeInterval(-2 * 86_400)
            let withoutAirQuality = (0 ..< 48).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_433_200 - Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions()
                )
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { withoutAirQuality }.eraseToAnyUnitOfWork() }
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
                DeferredTask<[AirQualityReading]> { throw AirQualityHistoryError.unavailable }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expectedResults = [WeatherFillResult.filled(hours: 0), .filled(hours: 0)]
            // The first hour start after 2026-09-17T15:20Z, to the end of 15:00 today.
            let expectedInterval = DateInterval(start: Date(timeIntervalSince1970: 1_789_660_800), end: Date(timeIntervalSince1970: 1_797_436_800))
            let sut = Container.weatherFill()

            let actualResults = [
                try await sut.fill(until: now).execute(),
                try await sut.fill(until: now.addingTimeInterval(60)).execute()
            ]

            #expect(actualResults == expectedResults)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .value(expectedInterval)).called(2)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .any).called(2)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.never)
            verify(historyStore).readings(in: .matching { $0.start < recentStart }).called(.never)
            verify(historyStore).append(.any).called(.never)
        }
    }

    // Each source waits until the other has been asked, which only asking both at once gets past; a
    // fill that asked one after the other would wait for ever, and the time limit would fail it.
    @Test func theWeatherAndTheAirQualityAreAskedForAtOnce() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let weatherAsked = SingleValueSubject<Void>()
            let airQualityAsked = SingleValueSubject<Void>()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask {
                    try? weatherAsked.send()
                    try await airQualityAsked.execute()
                    return [PressureReading(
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
                    try? airQualityAsked.send()
                    try await weatherAsked.execute()
                    return [AirQualityReading(timestamp: thirteen, airQuality: AirQuality(usAirQualityIndex: 42))]
                }
                .eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.pressureHistoryStore.useProduction()
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = [
                PressureReading(
                    pressure: Measurement(value: 1_009, unit: .hectopascals),
                    timestamp: thirteen,
                    source: .weather,
                    conditions: WeatherConditions(),
                    airQuality: AirQuality(usAirQualityIndex: 42),
                    retrievedAt: now
                )
            ]
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: now).execute()

            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now)
            ).execute()
            #expect(actual == expected)
        }
    }
}

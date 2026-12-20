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

// A request may cover held hours between missing ones (BackfillPlan), so what comes back can hold
// hours the history already has. Here the weather source is mocked to answer with them. `now` is
// 2026-12-16T15:20Z (1_797_434_400); 13:00 that day is 1_797_426_000.
@Suite(.timeLimit(.minutes(1)))
struct WeatherFillHeldHoursTests {
    // Every hour of the last two days is held but 13:00 and 14:00; the answer holds 12:00 to 15:00.
    @Test func hoursTheHistoryAlreadyHoldsAreNotKeptAgainNorCounted() async throws {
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
            let answer = [-1, 0, 1, 2].map {
                PressureReading(
                    pressure: Measurement(value: 1_009, unit: .hectopascals),
                    timestamp: thirteen.addingTimeInterval(Double($0) * 3_600),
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
                DeferredTask { answer }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            // The air quality source answers with no hour, so each new hour carries an empty air quality.
            let expectedNew = [answer[1], answer[2]].map {
                PressureReading(
                    pressure: $0.pressure,
                    timestamp: $0.timestamp,
                    source: .weather,
                    conditions: $0.conditions,
                    airQuality: AirQuality(),
                    retrievedAt: now
                )
            }
            let expectedResult = WeatherFillResult.filled(hours: 2)
            let sut = Container.weatherFill()

            let actualResult = try await sut.fill(until: now).execute()

            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-3 * 86_400), end: now)
            ).execute()
            #expect(actualResult == expectedResult)
            #expect(actual.count == held.count + expectedNew.count)
            #expect(actual.filter { $0.pressure.converted(to: .hectopascals).value < 1_010 } == expectedNew)
        }
    }

    // The answer holds only 12:00, which the history has; the fill stores nothing and asks the
    // store for no write.
    @Test func anAnswerOfHeldHoursAloneWritesNothing() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let held = [
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: thirteen.addingTimeInterval(-3_600),
                    source: .weather,
                    conditions: WeatherConditions(),
                    airQuality: AirQuality()
                )
            ]
            let historyStore = MockPressureHistoryStore()
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { held }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { historyStore }
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask { held }.eraseToAnyUnitOfWork()
            }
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
            verify(historyStore).append(.any).called(.never)
        }
    }
}

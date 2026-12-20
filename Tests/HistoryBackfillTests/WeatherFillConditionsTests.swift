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

// Weather hours the history kept before the app asked the source for more than the pressure: the
// real fill and history store (in memory), over a mocked weather source and location. `now` is
// 2026-12-16T15:20Z (1_797_434_400); 13:00 that day is 1_797_426_000.
@Suite(.timeLimit(.minutes(1)))
struct WeatherFillConditionsTests {
    // A weather reading with only its pressure every hour of the last two days: none counts as the
    // hour's weather reading, so the fill goes back 90 days, as the first one does.
    @Test func weatherHoursKeptWithOnlyTheirPressureAreAskedForAgainNinetyDaysBack() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let pressureOnly = (0 ..< 48).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_433_200 - Double($0) * 3_600),
                    source: .weather
                )
            }
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(pressureOnly).execute()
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

    // While the last two days hold weather readings with only their pressure, as they do until the
    // refill succeeds (offline, say), each fill asks for the whole 90 days without reading the
    // history before those two days, which would open every barometer reading there every time.
    @Test func whileTheLastTwoDaysHoldOnlyPressureOnlyWeatherTheFillNeverReadsTheDaysBefore() async {
        await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let pressureOnly = [
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_426_000),
                    source: .weather
                )
            ]
            let recent = DateInterval(start: now.addingTimeInterval(-2 * 86_400), end: now)
            let historyStore = MockPressureHistoryStore()
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { pressureOnly }.eraseToAnyUnitOfWork() }
            Container.pressureHistoryStore.register { historyStore }
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask<[PressureReading]> { throw WeatherHistoryError.transportFailed }.eraseToAnyUnitOfWork()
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

            _ = try? await sut.fill(until: now).execute()
            _ = try? await sut.fill(until: now.addingTimeInterval(60)).execute()

            verify(historyStore).readings(in: .value(recent)).called(.once)
            verify(historyStore).readings(in: .any).called(2)
            verify(weatherHistory).hourlyWeather(at: .any, in: .value(expected), from: .value(.forecast)).called(2)
        }
    }

    // Only barometer readings in the last two days, and a weather reading with conditions from
    // 06:00 on 2026-12-10: the barometer's aren't weather readings without conditions, so the fill
    // starts the hour after that one rather than 90 days back.
    @Test func barometerReadingsInTheLastTwoDaysLeaveTheFillGoingBackToTheNewestWeatherReading() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            // 2026-12-10T06:00Z.
            let newest = Date(timeIntervalSince1970: 1_796_882_400)
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: newest,
                    source: .weather,
                    conditions: WeatherConditions(),
                    airQuality: AirQuality()
                ),
                PressureReading(
                    pressure: Measurement(value: 840, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-3_600),
                    source: .barometer
                )
            ]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(readings).execute()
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

    // 13:00 and 14:00 are kept with only their pressure, and the sources now give them with their
    // conditions and air quality. The fill keeps the new readings; compaction then keeps them alone; and the next
    // fill counts the hours as held, looking only at the last two days.
    @Test func anHourAskedForAgainKeepsItsConditionsAndIsNotAskedForAThirdTime() async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_434_400)
            let thirteen = Date(timeIntervalSince1970: 1_797_426_000)
            let location = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
            let pressureOnly = [thirteen, thirteen.addingTimeInterval(3_600)].map {
                PressureReading(pressure: Measurement(value: 1_009, unit: .hectopascals), timestamp: $0, source: .weather, location: location)
            }
            let air = AirQuality(pm25: 15.1, usAirQualityIndex: 64)
            let answer = [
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
                    )
                ),
                PressureReading(
                    pressure: Measurement(value: 1_008.8, unit: .hectopascals),
                    timestamp: thirteen.addingTimeInterval(3_600),
                    source: .weather,
                    location: location,
                    conditions: WeatherConditions(temperature: Measurement(value: 2.4, unit: .celsius), cloudCover: 95)
                )
            ]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(pressureOnly).execute()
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
                DeferredTask { [thirteen, thirteen.addingTimeInterval(3_600)].map { AirQualityReading(timestamp: $0, airQuality: air) } }
                    .eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expectedResult = WeatherFillResult.filled(hours: 2)
            let expected = answer.map {
                PressureReading(
                    pressure: $0.pressure,
                    timestamp: $0.timestamp,
                    source: $0.source,
                    location: $0.location,
                    conditions: $0.conditions,
                    airQuality: air,
                    retrievedAt: now
                )
            }
            let expectedNextResult = WeatherFillResult.filled(hours: 0)
            // From the first hour start after 2026-12-14T15:20Z to the end of 15:00 today.
            let expectedNext = DateInterval(start: Date(timeIntervalSince1970: 1_797_264_000), end: Date(timeIntervalSince1970: 1_797_436_800))
            let sut = Container.weatherFill()

            let actualResult = try await sut.fill(until: now).execute()
            _ = try await Container.pressureHistoryStore().compact(now: now).execute()
            let actualNextResult = try await sut.fill(until: now.addingTimeInterval(60)).execute()

            let actual = try await Container.pressureHistoryStore().readings(
                in: DateInterval(start: now.addingTimeInterval(-100 * 86_400), end: now)
            ).execute()
            #expect(actualResult == expectedResult)
            #expect(actual == expected)
            #expect(actualNextResult == expectedNextResult)
            verify(weatherHistory).hourlyWeather(at: .any, in: .value(expectedNext), from: .value(.forecast)).called(.once)
        }
    }
}

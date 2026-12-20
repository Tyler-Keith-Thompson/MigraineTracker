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

// The hour in progress: the fill keeps the weather source's estimate of it as soon as it asks, then
// asks again once the hour has ended and keeps the settled answer beside it, which every reader and
// compaction take over the estimate. The real fill and history store (in memory), over mocked
// weather and air quality sources and location. On 2026-12-16: 14:00 is 1_797_429_600, 15:00
// 1_797_433_200, 15:20 1_797_434_400, 15:40 1_797_435_600, 16:00 1_797_436_800, 16:05 1_797_437_100,
// 16:30 1_797_438_600, 17:00 1_797_440_400, 17:10 1_797_441_000 and 18:00 1_797_444_000.
@Suite(.timeLimit(.minutes(1)))
struct WeatherFillProvisionalTests {
    // The history holds every hour up to 14:00. At 15:20 the fill keeps 15:00's estimate, at 15:40
    // asks nothing, at 16:05 asks for 15:00 and 16:00, its weather and its air, and the answer for
    // 15:00, higher or lower than the estimate, is the one the history gives once superseded
    // readings are left out, and the one compaction keeps. At 16:30 nothing is asked, and at 17:10
    // only 16:00 and 17:00.
    @Test(arguments: [1_014.2, 1_011.8])
    func anHoursEstimateIsKeptAndThenReplacedByTheAnswerAfterTheHourEndsWhichIsNeverAskedForAgain(laterHectopascals: Double) async throws {
        try await withTestContainer {
            let fourteen = Date(timeIntervalSince1970: 1_797_429_600)
            let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
            let sixteen = Date(timeIntervalSince1970: 1_797_436_800)
            let seventeen = Date(timeIntervalSince1970: 1_797_440_400)
            let held = (0 ..< 50).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: fourteen.addingTimeInterval(-Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50),
                    airQuality: AirQuality(usAirQualityIndex: 30)
                )
            }
            @Sendable func answer(_ hectopascals: Double, at hour: Date) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: hectopascals, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 60)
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
            given(weatherHistory)
                .hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                    DeferredTask { [answer(1_013.0, at: fifteen)] }.eraseToAnyUnitOfWork()
                }
                .hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                    DeferredTask { [answer(laterHectopascals, at: fifteen), answer(1_012.5, at: sixteen)] }.eraseToAnyUnitOfWork()
                }
                .hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                    DeferredTask { [answer(1_012.9, at: sixteen), answer(1_012.0, at: seventeen)] }.eraseToAnyUnitOfWork()
                }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory)
                .hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                    DeferredTask { [AirQualityReading(timestamp: fifteen, airQuality: AirQuality(usAirQualityIndex: 40))] }.eraseToAnyUnitOfWork()
                }
                .hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                    DeferredTask {
                        [
                            AirQualityReading(timestamp: fifteen, airQuality: AirQuality(usAirQualityIndex: 55)),
                            AirQualityReading(timestamp: sixteen, airQuality: AirQuality(usAirQualityIndex: 50))
                        ]
                    }
                    .eraseToAnyUnitOfWork()
                }
                .hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                    DeferredTask {
                        [
                            AirQualityReading(timestamp: sixteen, airQuality: AirQuality(usAirQualityIndex: 52)),
                            AirQualityReading(timestamp: seventeen, airQuality: AirQuality(usAirQualityIndex: 48))
                        ]
                    }
                    .eraseToAnyUnitOfWork()
                }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let fifteenHour = DateInterval(start: fifteen, end: fifteen.addingTimeInterval(3_599))
            let expectedEstimate = PressureReading(
                pressure: Measurement(value: 1_013.0, unit: .hectopascals),
                timestamp: fifteen,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 60),
                airQuality: AirQuality(usAirQualityIndex: 40),
                retrievedAt: Date(timeIntervalSince1970: 1_797_434_400)
            )
            let expectedSettled = PressureReading(
                pressure: Measurement(value: laterHectopascals, unit: .hectopascals),
                timestamp: fifteen,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 60),
                airQuality: AirQuality(usAirQualityIndex: 55),
                retrievedAt: Date(timeIntervalSince1970: 1_797_437_100)
            )
            let expectedFirst = DateInterval(start: fifteen, end: sixteen)
            let expectedAgain = DateInterval(start: fifteen, end: seventeen)
            let expectedLast = DateInterval(start: sixteen, end: Date(timeIntervalSince1970: 1_797_444_000))
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: Date(timeIntervalSince1970: 1_797_434_400)).execute()
            let actualEstimate = try await Container.pressureHistoryStore().readings(in: fifteenHour).execute()
            _ = try await sut.fill(until: Date(timeIntervalSince1970: 1_797_435_600)).execute()
            _ = try await sut.fill(until: Date(timeIntervalSince1970: 1_797_437_100)).execute()
            let actualBoth = try await Container.pressureHistoryStore().readings(in: fifteenHour).execute()
            _ = try await Container.pressureHistoryStore().compact(now: Date(timeIntervalSince1970: 1_797_437_100)).execute()
            let actualCompacted = try await Container.pressureHistoryStore().readings(in: fifteenHour).execute()
            _ = try await sut.fill(until: Date(timeIntervalSince1970: 1_797_438_600)).execute()
            _ = try await sut.fill(until: Date(timeIntervalSince1970: 1_797_441_000)).execute()

            #expect(actualEstimate == [expectedEstimate])
            let expectedProvisional: [Bool] = [true]
            #expect(actualEstimate.map(\.isProvisional) == expectedProvisional)
            #expect(Set(actualBoth) == [expectedEstimate, expectedSettled])
            #expect(actualBoth.removingSuperseded() == [expectedSettled])
            #expect(actualCompacted == [expectedSettled])
            verify(weatherHistory).hourlyWeather(at: .any, in: .value(expectedFirst), from: .value(.forecast)).called(.once)
            verify(weatherHistory).hourlyWeather(at: .any, in: .value(expectedAgain), from: .value(.forecast)).called(.once)
            verify(weatherHistory).hourlyWeather(at: .any, in: .value(expectedLast), from: .value(.forecast)).called(.once)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(3)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .value(expectedFirst)).called(.once)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .value(expectedAgain)).called(.once)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .value(expectedLast)).called(.once)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .any).called(3)
        }
    }

    // Readings kept before readings carried a time of retrieval, up to 16:00, count as settled: at
    // 16:05, 15:00 isn't asked for again, however recent it is.
    @Test func anHourHeldByAReadingWithNoTimeOfRetrievalIsNotAskedForAgain() async throws {
        try await withTestContainer {
            let sixteen = Date(timeIntervalSince1970: 1_797_436_800)
            let held = (0 ..< 50).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: sixteen.addingTimeInterval(-Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50),
                    airQuality: AirQuality(usAirQualityIndex: 30)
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
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = WeatherFillResult.filled(hours: 0)
            let sut = Container.weatherFill()

            let actual = try await sut.fill(until: Date(timeIntervalSince1970: 1_797_437_100)).execute()

            #expect(actual == expected)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.never)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .any).called(.never)
        }
    }

    // The history holds 15:00's estimate retrieved at 15:10 with its air, then a later one retrieved
    // at 15:20 without (the air quality source failed then). The later estimate is the one that
    // counts, so at 15:40 the fill asks for 15:00's air alone and keeps a copy of that estimate
    // carrying it, its time of retrieval kept.
    @Test func anHoursAirIsAskedForWhenItsLatestEstimateLacksItThoughAnEarlierOneHadIt() async throws {
        try await withTestContainer {
            let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
            let earlier = PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: fifteen,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 60),
                airQuality: AirQuality(usAirQualityIndex: 40),
                retrievedAt: fifteen.addingTimeInterval(10 * 60)
            )
            let latest = PressureReading(
                pressure: Measurement(value: 1_013.5, unit: .hectopascals),
                timestamp: fifteen,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 62),
                retrievedAt: fifteen.addingTimeInterval(20 * 60)
            )
            let held = (1 ..< 50).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: fifteen.addingTimeInterval(-Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50),
                    airQuality: AirQuality(usAirQualityIndex: 30)
                )
            } + [earlier, latest]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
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
                DeferredTask { [AirQualityReading(timestamp: fifteen, airQuality: AirQuality(usAirQualityIndex: 55))] }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expectedInterval = DateInterval(start: fifteen, end: fifteen.addingTimeInterval(3_600))
            let expectedCopy = PressureReading(
                pressure: Measurement(value: 1_013.5, unit: .hectopascals),
                timestamp: fifteen,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 62),
                airQuality: AirQuality(usAirQualityIndex: 55),
                retrievedAt: fifteen.addingTimeInterval(20 * 60)
            )
            let sut = Container.weatherFill()

            try await sut.fill(until: fifteen.addingTimeInterval(40 * 60)).execute()

            let actual = try await Container.pressureHistoryStore().readings(in: DateInterval(start: fifteen, duration: 1)).execute()
            #expect(Set(actual) == [earlier, latest, expectedCopy])
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .value(expectedInterval)).called(.once)
            verify(airQualityHistory).hourlyAirQuality(at: .any, in: .any).called(.once)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.never)
        }
    }

    // The history holds 15:00's estimate, retrieved at 15:20. At 16:05 the weather source fails
    // every way it can: the fill throws, and the history holds every reading it held, the estimate
    // included.
    @Test(arguments: [WeatherHistoryError.transportFailed, .rejected, .unavailable, .malformedResponse])
    func aLaterFillThatFailsLosesNoReading(error: WeatherHistoryError) async throws {
        try await withTestContainer {
            let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
            let held = (1 ..< 50).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: fifteen.addingTimeInterval(-Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50),
                    airQuality: AirQuality(usAirQualityIndex: 30)
                )
            } + [
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: fifteen,
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 60),
                    airQuality: AirQuality(usAirQualityIndex: 40),
                    retrievedAt: Date(timeIntervalSince1970: 1_797_434_400)
                )
            ]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
            let locationService = MockLocationService()
            given(locationService).lastKnownLocation().willProduce {
                DeferredTask<LocationService::Coordinate?> { LocationService::Coordinate(latitude: 39.74, longitude: -104.99) }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            let weatherHistory = MockWeatherHistoryService()
            given(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).willProduce { _, _, _ in
                DeferredTask<[PressureReading]> { throw error }.eraseToAnyUnitOfWork()
            }
            Container.weatherHistoryService.register { weatherHistory }
            let airQualityHistory = MockAirQualityHistoryService()
            given(airQualityHistory).hourlyAirQuality(at: .any, in: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = Set(held)
            let sut = Container.weatherFill()

            await #expect(throws: error) { try await sut.fill(until: Date(timeIntervalSince1970: 1_797_437_100)).execute() }

            let actual = try await Container.pressureHistoryStore().readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(Set(actual) == expected)
            #expect(actual.count == held.count)
        }
    }

    // The history holds 15:00's estimate, retrieved at 15:20. At 16:05 the fill is cancelled while
    // the weather source answers: the history holds every reading it held, the estimate included.
    @Test func aLaterFillCancelledWhileTheSourceAnswersLosesNoReading() async throws {
        try await withTestContainer {
            let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
            let held = (1 ..< 50).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: fifteen.addingTimeInterval(-Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50),
                    airQuality: AirQuality(usAirQualityIndex: 30)
                )
            } + [
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: fifteen,
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 60),
                    airQuality: AirQuality(usAirQualityIndex: 40),
                    retrievedAt: Date(timeIntervalSince1970: 1_797_434_400)
                )
            ]
            let asked = SingleValueSubject<Void>()
            let answer = SingleValueSubject<[PressureReading]>()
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
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = Set(held)
            let sut = Container.weatherFill()
            let work = sut.fill(until: Date(timeIntervalSince1970: 1_797_437_100))
            let fill = Task { try await work.execute() }
            try await asked.execute()

            fill.cancel()

            await #expect(throws: CancellationError.self) { try await fill.value }
            let actual = try await Container.pressureHistoryStore().readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(Set(actual) == expected)
            #expect(actual.count == held.count)
        }
    }

    // After three days away: the newest weather reading is 13:00's estimate on 2026-12-13
    // (1_797_166_800), retrieved at 13:20, the hours before it settled. Its hour has ended, so the fill
    // asks for it again with every hour since, up to the end of 15:00 today.
    @Test func afterATimeAwayAnEstimateWhoseHourHasEndedIsAskedForAgain() async throws {
        try await withTestContainer {
            let thirteen = Date(timeIntervalSince1970: 1_797_166_800)
            let held = (1 ..< 10).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: thirteen.addingTimeInterval(-Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50),
                    airQuality: AirQuality(usAirQualityIndex: 30)
                )
            } + [
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: thirteen,
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 60),
                    airQuality: AirQuality(usAirQualityIndex: 40),
                    retrievedAt: thirteen.addingTimeInterval(20 * 60)
                )
            ]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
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
            let expected = DateInterval(start: thirteen, end: Date(timeIntervalSince1970: 1_797_436_800))
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: Date(timeIntervalSince1970: 1_797_434_400)).execute()

            verify(weatherHistory).hourlyWeather(at: .any, in: .value(expected), from: .value(.forecast)).called(.once)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.once)
        }
    }

    // The estimate of 15:00, retrieved at 15:20, holds its hour until 16:00 and not at 16:00: a fill
    // at 16:00 exactly asks for 15:00 again, with 16:00.
    @Test func anEstimateHoldsItsHourNoLongerOnceTheHourHasEnded() async throws {
        try await withTestContainer {
            let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
            let held = (1 ..< 50).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: fifteen.addingTimeInterval(-Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50),
                    airQuality: AirQuality(usAirQualityIndex: 30)
                )
            } + [
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: fifteen,
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 60),
                    airQuality: AirQuality(usAirQualityIndex: 40),
                    retrievedAt: fifteen.addingTimeInterval(20 * 60)
                )
            ]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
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
            let expected = DateInterval(start: fifteen, end: fifteen.addingTimeInterval(2 * 3_600))
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: fifteen.addingTimeInterval(3_600)).execute()

            verify(weatherHistory).hourlyWeather(at: .any, in: .value(expected), from: .value(.forecast)).called(.once)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.once)
        }
    }

    // Offline for two days: the last two days hold only the estimate of 16:00 on 2026-12-14
    // (1_797_264_000), retrieved at 16:20, its hour long over, and the hours before it are settled.
    // That is no refill of hours kept without conditions: the fill reads the days before, and at
    // 15:20 on 2026-12-16 asks for 16:00 on the 14th onward, not for 90 days.
    @Test func anEndedEstimateAloneInTheLastTwoDaysIsNoReasonToAskForNinetyDays() async throws {
        try await withTestContainer {
            let sixteen = Date(timeIntervalSince1970: 1_797_264_000)
            let held = (1 ..< 10).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: sixteen.addingTimeInterval(-Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50),
                    airQuality: AirQuality(usAirQualityIndex: 30)
                )
            } + [
                PressureReading(
                    pressure: Measurement(value: 1_013, unit: .hectopascals),
                    timestamp: sixteen,
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 60),
                    airQuality: AirQuality(usAirQualityIndex: 40),
                    retrievedAt: sixteen.addingTimeInterval(20 * 60)
                )
            ]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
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
            let expected = DateInterval(start: sixteen, end: Date(timeIntervalSince1970: 1_797_436_800))
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: Date(timeIntervalSince1970: 1_797_434_400)).execute()

            verify(weatherHistory).hourlyWeather(at: .any, in: .value(expected), from: .value(.forecast)).called(.once)
            verify(weatherHistory).hourlyWeather(at: .any, in: .any, from: .any).called(.once)
        }
    }

    // The last two days hold weather without air, so the fill asks for the 90 days before them too.
    // There, 2026-12-11's 15:00 (1_797_001_200) is held by its estimate, retrieved at 15:20, and its
    // settled reading, retrieved at 16:05, neither with air. The air comes back for that hour: the
    // settled reading gets a copy carrying it, and the estimate none.
    @Test func onlyTheReadingThatHoldsAnEarlierHourGetsACopyCarryingItsAir() async throws {
        try await withTestContainer {
            let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
            let earlierHour = Date(timeIntervalSince1970: 1_797_001_200)
            let estimate = PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: earlierHour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 60),
                retrievedAt: earlierHour.addingTimeInterval(20 * 60)
            )
            let settled = PressureReading(
                pressure: Measurement(value: 1_011, unit: .hectopascals),
                timestamp: earlierHour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 64),
                retrievedAt: earlierHour.addingTimeInterval(65 * 60)
            )
            let held = (0 ..< 50).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: fifteen.addingTimeInterval(-Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50)
                )
            } + [estimate, settled]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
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
                DeferredTask { [AirQualityReading(timestamp: earlierHour, airQuality: AirQuality(usAirQualityIndex: 55))] }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expectedCopy = PressureReading(
                pressure: Measurement(value: 1_011, unit: .hectopascals),
                timestamp: earlierHour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 64),
                airQuality: AirQuality(usAirQualityIndex: 55),
                retrievedAt: earlierHour.addingTimeInterval(65 * 60)
            )
            let expected: Set = [estimate, settled, expectedCopy]
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: fifteen.addingTimeInterval(20 * 60)).execute()

            let actual = try await Container.pressureHistoryStore().readings(in: DateInterval(start: earlierHour, duration: 1)).execute()
            #expect(Set(actual) == expected)
            #expect(actual.count == expected.count)
        }
    }

    // The last two days hold weather without air, so the fill asks for the 90 days before them too.
    // There, 2026-12-11's 15:00 (1_797_001_200) holds only its estimate, retrieved at 15:20, without
    // air: the hour is long over, so the estimate holds it no more, and the air that comes back for
    // it is copied onto no reading.
    @Test func anEndedEstimateInTheEarlierDaysGetsNoCopyCarryingItsAir() async throws {
        try await withTestContainer {
            let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
            let earlierHour = Date(timeIntervalSince1970: 1_797_001_200)
            let estimate = PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: earlierHour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 60),
                retrievedAt: earlierHour.addingTimeInterval(20 * 60)
            )
            let held = (0 ..< 50).map {
                PressureReading(
                    pressure: Measurement(value: 1_012, unit: .hectopascals),
                    timestamp: fifteen.addingTimeInterval(-Double($0) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 50)
                )
            } + [estimate]
            Container.pressureHistoryStore.useProduction()
            try await Container.pressureHistoryStore().append(held).execute()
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
                DeferredTask { [AirQualityReading(timestamp: earlierHour, airQuality: AirQuality(usAirQualityIndex: 55))] }.eraseToAnyUnitOfWork()
            }
            Container.airQualityHistoryService.register { airQualityHistory }
            Container.storedWeatherReadings.useProduction()
            Container.weatherFill.useProduction()
            let expected = [estimate]
            let sut = Container.weatherFill()

            _ = try await sut.fill(until: fifteen.addingTimeInterval(20 * 60)).execute()

            let actual = try await Container.pressureHistoryStore().readings(in: DateInterval(start: earlierHour, duration: 1)).execute()
            #expect(actual == expected)
        }
    }
}

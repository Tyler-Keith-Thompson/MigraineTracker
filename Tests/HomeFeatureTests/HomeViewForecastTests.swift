import Afluent
import AfluentTesting
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import HistoryBackfill
import Hunches
import KeySharing
import LocationService
import MigraineLog
import MigraineLogging
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature

// The forecast's day ahead under the trend. The weather fill's feed (the real one, sent to by the
// test) brings the weather reading, at Denver's place, 2026-12-15T15:00Z, 1018 hPa; the screen then
// reads the forecast there through the mocked service. The barometer gives no reading, so nothing
// is saved. Where the screen's answer has no gate of its own, the test polls the inspection with
// `wait(until:timeout:)`.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewForecastTests {
    // 6.8 hPa down by 11:00 the next morning, 0.20 inHg; the hour after the reading and the day's
    // last hour fall less.
    @Test func aFallingForecastShowsHowFarAndByWhenTheyFallInLargeType() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    location: place
                )
                let forecast = WeatherForecast(readings: [(1, 1_016.0), (20, 1_011.2), (24, 1_013.0)].map { offset, pressure in
                    PressureReading(
                        pressure: Measurement(value: pressure, unit: .hectopascals),
                        timestamp: hour + Double(offset) * 3_600,
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                // Five minutes after the reading's hour began, as the fill reads it.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 300)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewForecastTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "falling 0.20 by 11:00\u{202F}AM tomorrow"
                let expectedLabel = "Forecast: pressure falling 0.20 inches of mercury by 11:00\u{202F}AM tomorrow"
                let sut = HomeView()
                let inspection = sut.inspection
                var actualLabel: String?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()

                    Container.storedWeatherReadings().send([weather])

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressureOutlook").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
                verify(forecastService).hourlyForecast(at: .value(place), from: .value(hour)).called(.once)
            }
        }
    }

    // The weather reading is 23:00 on Dec 20, the screen shows at 00:10 on Dec 21, and the pressure
    // is 6.8 hPa down, 0.20 inHg, by 03:00: that is today, the day of now, not of the reading.
    @Test func aTimeAfterMidnightIsTodayThoughTheWeatherReadingWasTheDayBefore() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_807_600)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    location: place
                )
                let forecast = WeatherForecast(readings: [(1, 1_017.0), (4, 1_011.2), (24, 1_013.0)].map { offset, pressure in
                    PressureReading(
                        pressure: Measurement(value: pressure, unit: .hectopascals),
                        timestamp: hour + Double(offset) * 3_600,
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                // 00:10 on Dec 21.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 70 * 60)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewForecastTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "falling 0.20 by 3:00\u{202F}AM today"
                let expectedLabel = "Forecast: pressure falling 0.20 inches of mercury by 3:00\u{202F}AM today"
                let sut = HomeView()
                let inspection = sut.inspection
                var actualLabel: String?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()

                    Container.storedWeatherReadings().send([weather])

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressureOutlook").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
                verify(forecastService).hourlyForecast(at: .value(place), from: .value(hour)).called(.once)
            }
        }
    }

    // The weather reading is 23:00, the screen shows at 02:10: the 18 hPa fall the forecast gave
    // for 01:00 is past, so the day ahead is the 6.8 hPa fall, 0.20 inHg, by 05:00.
    @Test func aForecastHourAlreadyPastIsNotTheDayAhead() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_807_600)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    location: place
                )
                let forecast = WeatherForecast(readings: [(2, 1_000.0), (6, 1_011.2), (24, 1_013.0)].map { offset, pressure in
                    PressureReading(
                        pressure: Measurement(value: pressure, unit: .hectopascals),
                        timestamp: hour + Double(offset) * 3_600,
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                // 02:10 on Dec 21.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 190 * 60)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewForecastTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "falling 0.20 by 5:00\u{202F}AM today"
                let expectedLabel = "Forecast: pressure falling 0.20 inches of mercury by 5:00\u{202F}AM today"
                let sut = HomeView()
                let inspection = sut.inspection
                var actualLabel: String?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()

                    Container.storedWeatherReadings().send([weather])

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressureOutlook").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
                verify(forecastService).hourlyForecast(at: .value(place), from: .value(hour)).called(.once)
            }
        }
    }

    // Half a hectopascal above the reading through the next day.
    @Test func aForecastWithinTwoHectopascalsThroughTheDaySaysSteadyForTheNextDay() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    location: place
                )
                let forecast = WeatherForecast(readings: (1 ... 24).map { offset in
                    PressureReading(
                        pressure: Measurement(value: 1_018.5, unit: .hectopascals),
                        timestamp: hour + Double(offset) * 3_600,
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                // Five minutes after the reading's hour began, as the fill reads it.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 300)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewForecastTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "steady for the next day"
                let expectedLabel = "Forecast: pressure steady for the next day"
                let sut = HomeView()
                let inspection = sut.inspection
                var actualLabel: String?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()

                    Container.storedWeatherReadings().send([weather])

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressureOutlook").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
            }
        }
    }

    // The trend shows (no trend yet, from one reading); the day ahead doesn't, nor any word of the
    // failure.
    @Test(arguments: [WeatherHistoryError.transportFailed, .unavailable, .rejected, .malformedResponse])
    func aForecastThatCanNotBeReadShowsNothing(error: WeatherHistoryError) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    location: place
                )
                let asked = SingleValueSubject<Void>()
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask<WeatherForecast> {
                        try? asked.send()
                        throw error
                    }
                    .eraseToAnyUnitOfWork()
                }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                // Five minutes after the reading's hour began, as the fill reads it.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 300)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewForecastTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                let inspection = sut.inspection
                var outlooks: Int?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()

                    Container.storedWeatherReadings().send([weather])

                    try await asked.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "No trend yet") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        outlooks = view.findAll(where: { (try? $0.accessibilityIdentifier()) == "pressureOutlook" }).count
                    }
                }

                #expect(outlooks == 0)
            }
        }
    }

    // The forecast never answers: after ten seconds by the home screen's clock the read is given up,
    // its request cancelled, and the day ahead isn't shown.
    @Test func aForecastThatDoesNotAnswerWithinTenSecondsIsGivenUpAndShowsNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    location: place
                )
                let asked = SingleValueSubject<Void>()
                let cancelled = SingleValueSubject<Void>()
                let never = SingleValueSubject<WeatherForecast>()
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask<WeatherForecast> {
                        try? asked.send()
                        do {
                            return try await never.execute()
                        } catch {
                            try? cancelled.send()
                            throw error
                        }
                    }
                    .eraseToAnyUnitOfWork()
                }
                let clock = TestClock()
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                // Five minutes after the reading's hour began, as the fill reads it.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 300)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(clock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewForecastTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                let inspection = sut.inspection
                var outlooks: Int?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    Container.storedWeatherReadings().send([weather])
                    try await asked.execute()
                    // The timeout's sleep is registered on the clock once the read waits on it.
                    try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))

                    await clock.advance(by: .seconds(10))

                    try await cancelled.execute()
                    try await inspection.inspect { view in
                        outlooks = view.findAll(where: { (try? $0.accessibilityIdentifier()) == "pressureOutlook" }).count
                    }
                }

                #expect(outlooks == 0)
            }
        }
    }

    // A weather reading kept before readings carried their place: the forecast isn't asked for.
    @Test func aWeatherReadingWithNoPlaceReadsNoForecastAndShowsNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let weather = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    location: nil
                )
                let forecastService = MockWeatherForecastService()
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                // Five minutes after the reading's hour began, as the fill reads it.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 300)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewForecastTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                let inspection = sut.inspection
                var outlooks: Int?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()

                    Container.storedWeatherReadings().send([weather])

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "No trend yet") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        outlooks = view.findAll(where: { (try? $0.accessibilityIdentifier()) == "pressureOutlook" }).count
                    }
                }

                #expect(outlooks == 0)
                verify(forecastService).hourlyForecast(at: .any, from: .any).called(.never)
            }
        }
    }

    // The fill stores 16:00's reading while 15:00's forecast shows: the forecast is read again for
    // it, and when that read fails the day ahead goes, rather than staying on an old forecast.
    @Test func aNewWeatherReadingReadsTheForecastAgainAndAFailureThenTakesTheDayAheadAway() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    location: place
                )
                let later = PressureReading(
                    pressure: Measurement(value: 1_017, unit: .hectopascals),
                    timestamp: hour + 3_600,
                    source: .weather,
                    location: place
                )
                let forecast = WeatherForecast(readings: [
                    PressureReading(
                        pressure: Measurement(value: 1_011.2, unit: .hectopascals),
                        timestamp: hour + 20 * 3_600,
                        source: .forecast,
                        location: place
                    )
                ])
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .value(hour)).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                given(forecastService).hourlyForecast(at: .any, from: .value(hour + 3_600)).willProduce { _, _ in
                    DeferredTask<WeatherForecast> { throw WeatherHistoryError.transportFailed }.eraseToAnyUnitOfWork()
                }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                // Five minutes after the reading's hour began, as the fill reads it.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 300)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewForecastTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "falling 0.20 by 11:00\u{202F}AM tomorrow"
                let sut = HomeView()
                let inspection = sut.inspection
                var outlooks: Int?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    Container.storedWeatherReadings().send([weather])
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )

                    Container.storedWeatherReadings().send([later])

                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let shown = view.findAll(where: { (try? $0.accessibilityIdentifier()) == "pressureOutlook" })
                            guard shown.isEmpty else {
                                throw InspectionError.notSupported("The day ahead still shows")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        outlooks = view.findAll(where: { (try? $0.accessibilityIdentifier()) == "pressureOutlook" }).count
                    }
                }

                #expect(outlooks == 0)
                verify(forecastService).hourlyForecast(at: .value(place), from: .value(hour + 3_600)).called(.once)
            }
        }
    }

    // The barometer's reading is saved as usual while the day ahead shows; no reading the history is
    // given is the forecast's.
    @Test func theForecastShownIsNeverKeptInTheHistory() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    location: place
                )
                let forecast = WeatherForecast(readings: [(1, 1_016.0), (20, 1_011.2), (24, 1_013.0)].map { offset, pressure in
                    PressureReading(
                        pressure: Measurement(value: pressure, unit: .hectopascals),
                        timestamp: hour + Double(offset) * 3_600,
                        source: .forecast,
                        location: place
                    )
                })
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { forecastService }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                // Five minutes after the reading's hour began, as the fill reads it.
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 300)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewForecastTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let saved = SingleValueSubject<Void>()
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try? saved.send() }.eraseToAnyUnitOfWork() }
                let barometer = PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: hour.addingTimeInterval(60),
                    source: .barometer
                )
                let expectedTitle = "falling 0.20 by 11:00\u{202F}AM tomorrow"
                let sut = HomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()
                    Container.storedWeatherReadings().send([weather])
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )

                    continuation.yield(barometer)

                    try await saved.execute()
                }

                verify(historyStore).append(.matching { readings in readings.contains { $0.source == .forecast } }).called(.never)
                verify(historyStore).append(.any).called(.once)
            }
        }
    }
}

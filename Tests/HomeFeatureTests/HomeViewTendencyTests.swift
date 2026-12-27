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
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature
@testable import PressureUnits

// The trend under the pressure. See HomeViewTests.swift for the gates: the mocked barometer hands
// the test its continuation, and a save the mocked store makes opens a gate once the screen has
// shown the reading it saves. The mocked store's history is the readings the screen reads at the
// first reading. The screen reads it apart from the readings, and shows the trend once the read
// returns, so a test that waits for a trend from it inspects until it shows (`wait(until:timeout:)`).
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewTendencyTests {
    @Test func aFallingHistoryShowsADownArrowAndTheChange() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_200)
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3 * 3_600),
                        source: .weather
                    ),
                    PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .weather)
                ]
                let reading = PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .barometer)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedChange = "-1.5 hPa in 3 h"
                let expectedSymbol = "arrow.down.right"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                var actualSymbol: String?
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedChange) }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        let tendency = try view.find(viewWithAccessibilityIdentifier: "pressureTendency")
                        _ = try tendency.find(text: expectedChange)
                        actualSymbol = try tendency.find(ViewType.Image.self).actualImage().name()
                    }
                }

                #expect(actualSymbol == expectedSymbol)
            }
        }
    }

    @Test func theTrendIsOneAccessibilityElementSayingTheTrendAndTheChanges() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_200)
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-24 * 3_600),
                        source: .weather
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3 * 3_600),
                        source: .weather
                    ),
                    PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .weather)
                ]
                let reading = PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .barometer)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expected = "Pressure falling fast, -2.5 hectopascals in 3 hours, -6.5 hectopascals in 24 hours"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                var actual: String?
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "-2.5 hPa in 3 h") }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "pressureTendency").accessibilityLabel().string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func theChangeShowsInInchesOfMercuryForAPersonWhoReadsThem() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_200)
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3 * 3_600),
                        source: .weather
                    ),
                    PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .weather)
                ]
                let reading = PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .barometer)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                // 1.5 hPa is 0.044 inHg.
                let expected = "-0.04 inHg in 3 h"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        _ = try view.find(viewWithAccessibilityIdentifier: "pressureTendency").find(text: expected)
                    }
                }
            }
        }
    }

    @Test func withNoReadingFromThreeHoursBeforeTheScreenSaysTheTrendShowsLater() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 1_013.5, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_200),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedTitle = "No trend yet"
                let expectedDetail = "It shows once weather data for the last 3 hours is in."

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                var imageCount: Int?
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()

                    try await sut.inspection.inspect { view in
                        let tendency = try view.find(viewWithAccessibilityIdentifier: "pressureTendency")
                        _ = try tendency.find(text: expectedTitle)
                        _ = try tendency.find(text: expectedDetail)
                        imageCount = tendency.findAll(ViewType.Image.self).count
                    }
                }

                #expect(imageCount == 0)
            }
        }
    }

    @Test func aHistoryThatCannotBeReadLeavesTheTrendUnknownAndThePressureShowing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let reading = PressureReading(
                    pressure: Measurement(value: 1_013.5, unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_349_200),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in
                    DeferredTask<[PressureReading]> { throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork()
                }
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedPressure = "1014"
                let expectedTrend = "No trend yet"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedPressure)
                        _ = try view.find(viewWithAccessibilityIdentifier: "pressureTendency").find(text: expectedTrend)
                    }
                }
            }
        }
    }

    @Test func eachNewReadingWorksTheTrendOutAgainAtItsTime() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_200)
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3 * 3_600),
                        source: .weather
                    ),
                    PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .weather)
                ]
                let first = PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .barometer)
                // More than half an hour after the newest weather reading, which then tells nothing.
                let second = PressureReading(
                    pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(30 * 60 + 1),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let firstSaved = SingleValueSubject<Void>()
                let secondSaved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                given(historyStore)
                    .append(.value([first])).willProduce { _ in DeferredTask { try firstSaved.send() }.eraseToAnyUnitOfWork() }
                    .append(.value([second])).willProduce { _ in DeferredTask { try secondSaved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedFirst = "-1.5 hPa in 3 h"
                let expectedSecond = "No trend yet"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(first)
                    try await firstSaved.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedFirst) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(viewWithAccessibilityIdentifier: "pressureTendency").find(text: expectedFirst)
                    }
                    continuation.yield(second)
                    try await secondSaved.execute()

                    try await sut.inspection.inspect { view in
                        let tendency = try view.find(viewWithAccessibilityIdentifier: "pressureTendency")
                        _ = try tendency.find(text: expectedSecond)
                    }
                }
            }
        }
    }

    @Test func theHistoryIsReadOnceForTheTwentyFiveHoursBeforeTheFirstReading() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_200)
                let first = PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .barometer)
                let second = PressureReading(
                    pressure: Measurement(value: 1_013.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(60),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let firstSaved = SingleValueSubject<Void>()
                let secondSaved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                given(historyStore)
                    .append(.value([first])).willProduce { _ in DeferredTask { try firstSaved.send() }.eraseToAnyUnitOfWork() }
                    .append(.value([second])).willProduce { _ in DeferredTask { try secondSaved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expected = DateInterval(start: now.addingTimeInterval(-25 * 3_600), end: now)

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(first)
                    try await firstSaved.execute()
                    continuation.yield(second)
                    try await secondSaved.execute()
                }

                verify(historyStore)
                    .readings(in: .value(expected)).called(.once)
                    .readings(in: .any).called(.once)
            }
        }
    }

    @Test func barometerReadingsAloneGiveNoTrend() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_200)
                // A fall the barometer saw, as it would on the way down a hill.
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-24 * 3_600),
                        source: .barometer
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3 * 3_600),
                        source: .barometer
                    )
                ]
                let reading = PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .barometer)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedTrend = "No trend yet"
                let expectedDetail = "It shows once weather data for the last 3 hours is in."

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()

                    try await sut.inspection.inspect { view in
                        let tendency = try view.find(viewWithAccessibilityIdentifier: "pressureTendency")
                        _ = try tendency.find(text: expectedTrend)
                        _ = try tendency.find(text: expectedDetail)
                    }
                }
            }
        }
    }

    @Test func withReadingsFromBothSourcesOnlyTheWeatherOnesCount() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_200)
                // Counted with the weather readings, the barometer's, at the same moments, would make the
                // pressure rise.
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3 * 3_600),
                        source: .weather
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3 * 3_600),
                        source: .barometer
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_013.5, unit: .hectopascals),
                        timestamp: now,
                        source: .weather
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_030.0, unit: .hectopascals),
                        timestamp: now,
                        source: .barometer
                    )
                ]
                let reading = PressureReading(pressure: Measurement(value: 1_030.0, unit: .hectopascals), timestamp: now, source: .barometer)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedDetail = "-1.5 hPa in 3 h"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedDetail) }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        let tendency = try view.find(viewWithAccessibilityIdentifier: "pressureTendency")
                        _ = try tendency.find(text: expectedDetail)
                    }
                }
            }
        }
    }

    // The history's read waits on a gate the test opens, so the readings arrive while it is pending.
    @Test func theReadingsShowWhileTheHistoryIsReadAndTheWeatherFigureAndTrendOnceItIs() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_200)
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3 * 3_600),
                        source: .weather
                    ),
                    PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .weather)
                ]
                let first = PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .barometer)
                let second = PressureReading(
                    pressure: Measurement(value: 1_010.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(60),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let release = SingleValueSubject<Void>()
                let firstSaved = SingleValueSubject<Void>()
                let secondSaved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in
                    DeferredTask {
                        try await release.execute()
                        return history
                    }
                    .eraseToAnyUnitOfWork()
                }
                given(historyStore)
                    .append(.value([first])).willProduce { _ in DeferredTask { try firstSaved.send() }.eraseToAnyUnitOfWork() }
                    .append(.value([second])).willProduce { _ in DeferredTask { try secondSaved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The barometer's line and the other kinds' risks are in the details, opened here.
                Container.homeModel().showsDetails = true
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedFirstPressure = "1014"
                let expectedSecondPressure = "1010"
                // Once the history is read, its newest weather reading is the figure, and the
                // barometer's newest the line under it.
                let expectedLocalPressure = "Here, by your phone's barometer: 1010 hPa"
                let expectedPendingTrend = "No trend yet"
                let expectedTrend = "-1.5 hPa in 3 h"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(first)
                    try await firstSaved.execute()
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedFirstPressure)
                        _ = try view.find(viewWithAccessibilityIdentifier: "pressureTendency").find(text: expectedPendingTrend)
                    }
                    continuation.yield(second)
                    try await secondSaved.execute()
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedSecondPressure)
                        _ = try view.find(viewWithAccessibilityIdentifier: "pressureTendency").find(text: expectedPendingTrend)
                    }

                    try release.send()

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTrend) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: expectedFirstPressure)
                        _ = try view.find(text: expectedLocalPressure)
                    }
                }

                verify(historyStore).readings(in: .any).called(.once)
            }
        }
    }

    // The failed read's answer comes before the next reading: it fails at once, while the save the
    // test waits for first looks up the location and then writes.
    @Test func aHistoryReadThatFailsIsTriedOnceMoreAtTheNextReading() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_200)
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(-3 * 3_600),
                        source: .weather
                    ),
                    PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .weather)
                ]
                let first = PressureReading(pressure: Measurement(value: 1_013.5, unit: .hectopascals), timestamp: now, source: .barometer)
                let second = PressureReading(
                    pressure: Measurement(value: 1_013.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(60),
                    source: .barometer
                )
                let firstSpan = DateInterval(start: now.addingTimeInterval(-25 * 3_600), end: now)
                let secondSpan = DateInterval(start: second.timestamp.addingTimeInterval(-25 * 3_600), end: second.timestamp)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let firstSaved = SingleValueSubject<Void>()
                let secondSaved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore)
                    .readings(in: .value(firstSpan)).willProduce { _ in
                        DeferredTask<[PressureReading]> { throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork()
                    }
                    .readings(in: .value(secondSpan)).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                given(historyStore)
                    .append(.value([first])).willProduce { _ in DeferredTask { try firstSaved.send() }.eraseToAnyUnitOfWork() }
                    .append(.value([second])).willProduce { _ in DeferredTask { try secondSaved.send() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedTrend = "-1.5 hPa in 3 h"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(first)
                    try await firstSaved.execute()
                    continuation.yield(second)
                    try await secondSaved.execute()

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTrend) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(historyStore)
                    .readings(in: .value(firstSpan)).called(.once)
                    .readings(in: .value(secondSpan)).called(.once)
            }
        }
    }

    // As above: each failed read's answer comes before the next reading.
    @Test func afterTwoFailedHistoryReadsTheHistoryIsNotReadAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_200)
                let readings = (0 ..< 3).map { minute in
                    PressureReading(
                        pressure: Measurement(value: 1_013.0, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(minute) * 60),
                        source: .barometer
                    )
                }
                let saves = readings.map { _ in SingleValueSubject<Void>() }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in
                    DeferredTask<[PressureReading]> { throw PressureHistoryError.cannotFetch }.eraseToAnyUnitOfWork()
                }
                for (reading, saved) in zip(readings, saves) {
                    given(historyStore).append(.value([reading])).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.locationService.register { locationService }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencyTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let expectedTrend = "No trend yet"

                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    for (reading, saved) in zip(readings, saves) {
                        continuation.yield(reading)
                        try await saved.execute()
                    }

                    try await sut.inspection.inspect { view in
                        _ = try view.find(viewWithAccessibilityIdentifier: "pressureTendency").find(text: expectedTrend)
                    }
                }

                verify(historyStore).readings(in: .any).called(2)
            }
        }
    }
}

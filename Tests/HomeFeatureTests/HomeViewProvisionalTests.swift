import Afluent
import AfluentTesting
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import DesignSystem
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

// The weather source's estimate of the hour in progress: the fill keeps it as soon as it asks, so
// the figure shows it, with its hour's time, until the hour's settled reading supersedes it. Weather
// readings reach the screen from the history and from the feed the weather fill sends to (the real
// feed, sent to by the test); see HomeViewTests.swift for the gates. Where the screen's answer to the
// feed has no gate of its own, the test polls the inspection with `wait(until:timeout:)`.
// 2026-12-15T15:00Z is 1_797_346_800; 1018 hPa is 30.06 inHg and 1014 hPa 29.94 inHg.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewProvisionalTests {
    // At 15:20 the fill stores its estimate of 15:00, retrieved then: the figure is the estimate,
    // updated at 3:00 PM, the hour it stands for.
    @Test func partwayThroughAnHourTheFigureIsTheFillsEstimateOfIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_019.5, unit: .hectopascals),
                        timestamp: hour.addingTimeInterval(-3_600),
                        source: .weather
                    )
                ]
                let estimate = PressureReading(
                    pressure: Measurement(value: 1_018, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    retrievedAt: hour.addingTimeInterval(20 * 60)
                )
                let barometer = PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: hour.addingTimeInterval(15 * 60),
                    source: .barometer
                )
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewProvisionalTests.\(UUID().uuidString)"))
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
                let expectedFigure = "30.06"
                let expectedLabel = "Air pressure 30.06 inches of mercury, updated 3:00\u{202F}PM"
                let sut = HomeView()
                let inspection = sut.inspection
                var actualLabel: String?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()
                    continuation.yield(barometer)
                    try await saved.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "30.11") }) != nil,
                        timeout: .seconds(5)
                    )

                    Container.storedWeatherReadings().send([estimate])

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedFigure) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
            }
        }
    }

    // The history holds 15:00's estimate, retrieved at 15:20, before its settled reading, retrieved
    // at 16:05: the figure is the settled one, though it comes second and is lower.
    @Test func anHoursSettledReadingIsTheFigureOverItsEstimate() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_018, unit: .hectopascals),
                        timestamp: hour,
                        source: .weather,
                        retrievedAt: hour.addingTimeInterval(20 * 60)
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_014, unit: .hectopascals),
                        timestamp: hour,
                        source: .weather,
                        retrievedAt: hour.addingTimeInterval(65 * 60)
                    )
                ]
                let barometer = PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: hour.addingTimeInterval(66 * 60),
                    source: .barometer
                )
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewProvisionalTests.\(UUID().uuidString)"))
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
                let expectedLabel = "Air pressure 29.94 inches of mercury, updated 3:00\u{202F}PM"
                let sut = HomeView()
                let inspection = sut.inspection
                var actualLabel: String?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    let continuation = try await started.execute()
                    continuation.yield(barometer)
                    try await saved.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "29.94") }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
            }
        }
    }
}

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

// The two series on the screen: the weather source's sea-level pressure as the figure, and the
// phone barometer's under it. Weather readings reach the screen from the history and from the feed
// the weather fill sends to (the real feed, sent to by the test); see HomeViewTests.swift for the
// gates. Where the screen's answer to the feed has no gate of its own, the test polls the inspection
// with `wait(until:timeout:)`.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewWeatherTests {
    // 2026-12-15T15:00Z: Denver's sea-level pressure, 1018 hPa (30.06 inHg), and its barometer's
    // 843.6 hPa (24.91 inHg) a minute later. The device's name is the environment's, which the app's
    // root sets: an iPad with a barometer names its own.
    @Test(arguments: [("iPhone", "phone"), ("iPad", "iPad")])
    func withTheHistorysWeatherReadingTheFigureIsItsAndTheBarometersIsTheLineUnderItNamingTheDevice(
        deviceName: String,
        expectedDevice: String
    ) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let weather = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
                let barometer = PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: hour.addingTimeInterval(60),
                    source: .barometer
                )
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let saved = SingleValueSubject<Void>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [weather] }.eraseToAnyUnitOfWork() }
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewWeatherTests.\(UUID().uuidString)"))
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
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedLabel = "Air pressure 30.06 inches of mercury, updated 3:00\u{202F}PM"
                let expectedLocal = "Here, by your \(expectedDevice)'s barometer: 24.91 inHg"
                let expectedLocalLabel = "Here, by your \(expectedDevice)'s barometer, 24.91 inches of mercury"
                let sut = HomeView()
                let inspection = sut.inspection
                var actualLabel: String?
                var actualLocalLabel: String?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                        .environment(\.deviceName, deviceName)
                ) {
                    let continuation = try await started.execute()
                    continuation.yield(barometer)
                    try await saved.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedLocal) }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                        actualLocalLabel = try view.find(viewWithAccessibilityIdentifier: "localPressure").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == expectedLabel)
                #expect(actualLocalLabel == expectedLocalLabel)
            }
        }
    }

    // The fill stores readings before the barometer's first: the figure is the weather's, with no
    // line under it, and the history is read for the day before it.
    @Test func weatherReadingsTheFillStoresBeforeTheBarometersFirstShowAlone() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let weather = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewWeatherTests.\(UUID().uuidString)"))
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
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedLabel = "Air pressure 30.06 inches of mercury, updated 3:00\u{202F}PM"
                let expectedSpan = DateInterval(start: hour.addingTimeInterval(-25 * 3_600), end: hour)
                let sut = HomeView()
                let inspection = sut.inspection
                var actualLabel: String?
                var localLines: Int?

                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()

                    Container.storedWeatherReadings().send([weather])

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "30.06") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "pressure").accessibilityLabel().string()
                        localLines = view.findAll(where: { (try? $0.accessibilityIdentifier()) == "localPressure" }).count
                    }
                }

                #expect(actualLabel == expectedLabel)
                #expect(localLines == 0)
                verify(historyStore).readings(in: .value(expectedSpan)).called(.once)
            }
        }
    }

    // The history's newest weather reading is from 14:00; the fill then stores 15:00's. The figure
    // and the trend move to it, the history read only once.
    @Test func aWeatherReadingTheFillStoresWhileTheScreenShowsBecomesTheFigureAndMovesTheTrend() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let history = [
                    PressureReading(
                        pressure: Measurement(value: 1_020, unit: .hectopascals),
                        timestamp: hour.addingTimeInterval(-3 * 3_600),
                        source: .weather
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_019.5, unit: .hectopascals),
                        timestamp: hour.addingTimeInterval(-3_600),
                        source: .weather
                    )
                ]
                let stored = PressureReading(pressure: Measurement(value: 1_018, unit: .hectopascals), timestamp: hour, source: .weather)
                let barometer = PressureReading(
                    pressure: Measurement(value: 84.36, unit: .kilopascals),
                    timestamp: hour.addingTimeInterval(-50 * 60),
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewWeatherTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedBefore = "1020"
                let expectedAfter = "1018"
                let expectedTrendBefore = "No trend yet"
                let expectedDetailAfter = "-2.0 hPa in 3 h"
                let sut = HomeView()
                let inspection = sut.inspection

                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(barometer)
                    try await saved.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedBefore) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(viewWithAccessibilityIdentifier: "pressureTendency").find(text: expectedTrendBefore)
                    }

                    Container.storedWeatherReadings().send([stored])

                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedAfter) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        _ = try view.find(viewWithAccessibilityIdentifier: "pressureTendency").find(text: expectedDetailAfter)
                    }
                }

                verify(historyStore).readings(in: .any).called(.once)
            }
        }
    }
}

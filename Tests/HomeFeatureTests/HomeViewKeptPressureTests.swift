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
import Synchronization
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature

// The pressure HomeModel keeps between the screen's appearances: the tab bar makes the screen again
// each time, and the day's line shows at once from what the last one kept, so it isn't drawn on
// again. The history holds two weather readings, 1016 hPa at 15:00Z and 1018 at 16:00Z on
// 2026-12-15, with no place, so no forecast is read. Each screen's barometer gives one reading, five
// minutes after the second, which the screen saves; the test waits on the save. Where the screen's
// answer has no gate of its own, the test polls the inspection with `wait(until:timeout:)`. See
// HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewKeptPressureTests {
    // Before its barometer gives a reading, the second screen draws the line the first one did, and
    // its reading asks the history nothing, as nothing else wrote to it meanwhile.
    @Test func aScreenMadeAgainShowsTheKeptLineAtOnceAndReadsNoHistory() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let history = [(0.0, 1_016.0), (3_600, 1_018)].map { offset, pressure in
                    PressureReading(pressure: Measurement(value: pressure, unit: .hectopascals), timestamp: hour + offset, source: .weather)
                }
                let firstStarted = SingleValueSubject<PressureReadings.Continuation>()
                let secondStarted = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService)
                    .readings().willReturn(PressureReadings { try? firstStarted.send($0) })
                    .readings().willReturn(PressureReadings { try? secondStarted.send($0) })
                let saves = Mutex(0)
                let secondSaved = SingleValueSubject<Void>()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
                given(historyStore).append(.any).willProduce { _ in
                    DeferredTask {
                        if saves.withLock({ count in
                            count += 1
                            return count
                        }) == 2 {
                            try secondSaved.send()
                        }
                    }
                    .eraseToAnyUnitOfWork()
                }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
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
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 3_900)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKeptPressureTests.\(UUID().uuidString)"))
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
                let barometer = PressureReading(
                    pressure: Measurement(value: 1_010, unit: .hectopascals),
                    timestamp: hour + 3_900,
                    source: .barometer
                )
                let later = PressureReading(
                    pressure: Measurement(value: 1_010, unit: .hectopascals),
                    timestamp: hour + 4_200,
                    source: .barometer
                )
                let expectedTimes = [hour, hour + 3_600]
                var actualTimesAtOnce: [Date]?

                let first = HomeView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await firstStarted.execute().yield(barometer)
                    try await wait(
                        until: (try? await firstInspection.inspect { view in _ = try view.find(PressureSparkline.self) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let sut = HomeView()
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await sut.inspection.inspect { view in
                        actualTimesAtOnce = try view.find(PressureSparkline.self).actualView().recorded.map(\.time)
                    }
                    try await secondStarted.execute().yield(later)
                    try await secondSaved.execute()
                }

                #expect(actualTimesAtOnce == expectedTimes)
                verify(historyStore).readings(in: .any).called(.once)
            }
        }
    }

    // While the screen was away the fill kept a reading of 17:00Z, 1012 hPa, which moved the history's
    // revision: the second screen shows the kept line at once, then reads the history again at its
    // barometer's reading and draws the newer one.
    @Test func aScreenMadeAgainAfterTheHistoryChangedReadsItAgainAndShowsTheNewerReading() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let hour = Date(timeIntervalSince1970: 1_797_346_800)
                let kept = [(0.0, 1_016.0), (3_600, 1_018)].map { offset, pressure in
                    PressureReading(pressure: Measurement(value: pressure, unit: .hectopascals), timestamp: hour + offset, source: .weather)
                }
                let newer = PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: hour + 7_200, source: .weather)
                let history = Mutex(kept)
                let revision = Mutex(0)
                let firstStarted = SingleValueSubject<PressureReadings.Continuation>()
                let secondStarted = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService)
                    .readings().willReturn(PressureReadings { try? firstStarted.send($0) })
                    .readings().willReturn(PressureReadings { try? secondStarted.send($0) })
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willProduce { revision.withLock { $0 } }
                given(historyStore).readings(in: .any).willProduce { _ in
                    let readings = history.withLock { $0 }
                    return DeferredTask { readings }.eraseToAnyUnitOfWork()
                }
                given(historyStore).append(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                let locationService = MockLocationService()
                given(locationService).currentLocation().willProduce {
                    DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
                }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { historyStore }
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
                let wallClock = MockWallClock()
                given(wallClock).now.willReturn(hour + 7_500)
                Container.migraineLogClock.register { wallClock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKeptPressureTests.\(UUID().uuidString)"))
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
                let barometer = PressureReading(
                    pressure: Measurement(value: 1_010, unit: .hectopascals),
                    timestamp: hour + 3_900,
                    source: .barometer
                )
                let later = PressureReading(
                    pressure: Measurement(value: 1_008, unit: .hectopascals),
                    timestamp: hour + 7_500,
                    source: .barometer
                )
                let expectedAtOnce = hour + 3_600
                let expectedAfter = hour + 7_200
                var actualAtOnce: Date?
                var actualAfter: Date?

                let first = HomeView()
                let firstInspection = first.inspection
                try await ViewHosting.host(first.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await firstStarted.execute().yield(barometer)
                    try await wait(
                        until: (try? await firstInspection.inspect { view in _ = try view.find(PressureSparkline.self) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                history.withLock { $0.append(newer) }
                revision.withLock { $0 += 1 }
                let sut = HomeView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await inspection.inspect { view in
                        actualAtOnce = try view.find(PressureSparkline.self).actualView().latest.time
                    }
                    try await secondStarted.execute().yield(later)
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try view.find(PressureSparkline.self).actualView().latest.time == expectedAfter else {
                                throw CancellationError()
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await inspection.inspect { view in
                        actualAfter = try view.find(PressureSparkline.self).actualView().latest.time
                    }
                }

                #expect(actualAtOnce == expectedAtOnce)
                #expect(actualAfter == expectedAfter)
                verify(historyStore).readings(in: .any).called(.exactly(2))
            }
        }
    }
}

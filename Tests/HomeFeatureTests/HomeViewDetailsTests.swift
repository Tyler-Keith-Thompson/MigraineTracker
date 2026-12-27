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
import LocalNotificationsModule
import LocationService
import MigraineLog
import MigraineLogging
@testable import MigrainePrediction
import MigraineRiskService
import Mockable
import PressureHistory
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature
@testable import PressureUnits

// Home's details, closed until the person opens them, and the offer of notifications, which the
// person can put away for good. The weather's history falls 6.5 hPa over a day to 1013.5 hPa, and the
// barometer reads 1010 hPa. A dismissal is kept in UserDefaults of a suite each test makes its own,
// so no test sees another's. See HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewDetailsTests {
    @Test func theDetailsStayClosedUntilTappedThenShowTheBarometerAndTheDaysChange() async throws {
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
                let reading = PressureReading(pressure: Measurement(value: 1_010.0, unit: .hectopascals), timestamp: now, source: .barometer)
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewDetailsTests.\(UUID().uuidString)"))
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
                let expectedClosedValue = "Hidden"
                let expectedOpenValue = "Shown"
                let expectedLocal = "Here, by your phone's barometer: 1010 hPa"
                let expectedDayChange = "Pressure -6.5 hPa in 24 hours"
                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                var actualClosedValue: String?
                var actualShowsLocalWhileClosed = true
                var actualOpenValue: String?
                var actualDayChange: String?

                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    let continuation = try await started.execute()
                    continuation.yield(reading)
                    try await saved.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "-2.5 hPa in 3 h") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualClosedValue = try view.find(viewWithAccessibilityIdentifier: "homeDetails").accessibilityValue().string()
                        actualShowsLocalWhileClosed = (try? view.find(viewWithAccessibilityIdentifier: "localPressure")) != nil
                        try view.find(viewWithAccessibilityIdentifier: "homeDetails").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedLocal) }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualOpenValue = try view.find(viewWithAccessibilityIdentifier: "homeDetails").accessibilityValue().string()
                        actualDayChange = try view.find(viewWithAccessibilityIdentifier: "pressureDayChange").accessibilityLabel().string()
                    }
                }

                #expect(actualClosedValue == expectedClosedValue)
                #expect(!actualShowsLocalWhileClosed)
                #expect(actualOpenValue == expectedOpenValue)
                #expect(actualDayChange == expectedDayChange)
            }
        }
    }

    @Test func dismissingTheOfferTakesItAwayForGoodWithoutAskingAndLeavesTheRisk() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let defaults = try #require(UserDefaults(suiteName: "HomeViewDetailsTests.dismissing.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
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
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    AsyncStream { continuation in
                        continuation.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                            probability: 0.9,
                            median: 0.9,
                            interval: 0.9 ... 0.9,
                            usualProbability: 0.4,
                            migrainesLogged: 6
                        ))]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                let expectedReason = "Let Headfront ask how you are when your risk is high, once a day at most."
                var actualOffers = -1
                var actualShowsRisk = false

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    _ = try await started.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedReason) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "dismissNotifyMe").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedReason) }) == nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualShowsRisk = (try? view.find(text: "High migraine risk")) != nil
                        actualOffers = view.findAll(ViewType.Button.self, where: { (try? $0.accessibilityIdentifier()) == "notifyMe" }).count
                    }
                }
                let actualKept = defaults.bool(forKey: "homeNotificationOfferDismissed")

                #expect(actualShowsRisk)
                #expect(actualOffers == 0)
                #expect(actualKept)
                verify(riskService).requestNotificationPermission().called(.never)
            }
        }
    }

    @Test func anOfferDismissedBeforeIsNeverShownAndThePermissionIsNotRead() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let defaults = try #require(UserDefaults(suiteName: "HomeViewDetailsTests.dismissedBefore.\(UUID().uuidString)"))
                defaults.set(true, forKey: "homeNotificationOfferDismissed")
                Container.homeDefaults.register { defaults }
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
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
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    AsyncStream { continuation in
                        continuation.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                            probability: 0.9,
                            median: 0.9,
                            interval: 0.9 ... 0.9,
                            usualProbability: 0.4,
                            migrainesLogged: 6
                        ))]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                var actualOffers = -1

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    _ = try await started.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "High migraine risk") }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualOffers = view.findAll(ViewType.Button.self, where: { (try? $0.accessibilityIdentifier()) == "notifyMe" }).count
                    }
                }

                #expect(actualOffers == 0)
                verify(riskService).notificationPermission().called(.never)
            }
        }
    }
}

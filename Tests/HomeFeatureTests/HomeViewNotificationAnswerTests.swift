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
import MigraineRiskService
import Mockable
import PressureHistory
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature
@testable import MigrainePrediction
@testable import PressureUnits

// What the offer of a notification says once the person has answered the system's question: allowed,
// refused, or not asked at all, on screen where they tapped and to VoiceOver. See
// HomeViewRiskTests.swift for how the screen is set up and withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewNotificationAnswerTests {
    @Test func allowingTheNotificationSaysHeadfrontWillAsk() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRiskTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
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
                given(riskService).requestNotificationPermission().willProduce {
                    DeferredTask { NotificationPermission.allowed }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let expectedReason = "Let Headfront ask how you are when your risk is high, once a day at most."
                let expected = "Headfront will ask how you are when your risk is high."
                var actual: String?
                var actualOffers = -1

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
                        try view.find(viewWithAccessibilityIdentifier: "notifyMe").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "notifyMeAllowed")
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "High migraine risk")
                        actual = try view.find(viewWithAccessibilityIdentifier: "notifyMeAllowed").find(ViewType.Text.self).string()
                        actualOffers = view.findAll(ViewType.Button.self, where: { (try? $0.accessibilityIdentifier()) == "notifyMe" }).count
                    }
                }

                #expect(actual == expected)
                #expect(actualOffers == 0)
                verify(announcements).announce(.value(expected)).called(.once)
                verify(announcements).announce(.any).called(.once)
                verify(riskService).requestNotificationPermission().called(.once)
            }
        }
    }

    @Test func refusingTheNotificationSaysTheyAreOffAndWhereToAllowThem() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRiskTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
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
                given(riskService).requestNotificationPermission().willProduce {
                    DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let expectedReason = "Let Headfront ask how you are when your risk is high, once a day at most."
                let expected = "Notifications are off for Headfront. Turn them on in your iPhone's Settings to be asked when your risk is high."
                var actual: String?
                var actualOffers = -1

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
                        try view.find(viewWithAccessibilityIdentifier: "notifyMe").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "notifyMeRefused")
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "High migraine risk")
                        actual = try view.find(viewWithAccessibilityIdentifier: "notifyMeRefused").find(ViewType.Text.self).string()
                        actualOffers = view.findAll(ViewType.Button.self, where: { (try? $0.accessibilityIdentifier()) == "notifyMe" }).count
                    }
                }

                #expect(actual == expected)
                #expect(actualOffers == 0)
                verify(announcements).announce(.value(expected)).called(.once)
                verify(announcements).announce(.any).called(.once)
                verify(riskService).requestNotificationPermission().called(.once)
            }
        }
    }

    @Test func aQuestionTheSystemCouldntAskSaysSoAndKeepsTheOffer() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRiskTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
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
                given(riskService).requestNotificationPermission().willProduce {
                    DeferredTask<NotificationPermission> { throw LocalNotificationsError.cannotPost }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let expectedReason = "Let Headfront ask how you are when your risk is high, once a day at most."
                let expected = "That didn't work. Try again."
                let expectedOffers = 1
                var actual: String?
                var actualOffers = -1
                var isOfferOn = false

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
                        try view.find(viewWithAccessibilityIdentifier: "notifyMe").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "notifyMeFailed")
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "High migraine risk")
                        actual = try view.find(viewWithAccessibilityIdentifier: "notifyMeFailed").find(ViewType.Text.self).string()
                        isOfferOn = try !view.find(viewWithAccessibilityIdentifier: "notifyMe").button().isDisabled()
                        actualOffers = view.findAll(ViewType.Button.self, where: { (try? $0.accessibilityIdentifier()) == "notifyMe" }).count
                    }
                }

                #expect(actual == expected)
                #expect(actualOffers == expectedOffers)
                #expect(isOfferOn)
                verify(announcements).announce(.value(expected)).called(.once)
                verify(announcements).announce(.any).called(.once)
                verify(riskService).requestNotificationPermission().called(.once)
            }
        }
    }

    @Test func aQuestionLeftUnansweredSaysSoAndKeepsTheOffer() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRiskTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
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
                given(riskService).requestNotificationPermission().willProduce {
                    DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let expectedReason = "Let Headfront ask how you are when your risk is high, once a day at most."
                let expected = "That didn't work. Try again."
                let expectedOffers = 1
                var actual: String?
                var actualOffers = -1
                var isOfferOn = false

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
                        try view.find(viewWithAccessibilityIdentifier: "notifyMe").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "notifyMeFailed")
                        }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "High migraine risk")
                        actual = try view.find(viewWithAccessibilityIdentifier: "notifyMeFailed").find(ViewType.Text.self).string()
                        isOfferOn = try !view.find(viewWithAccessibilityIdentifier: "notifyMe").button().isDisabled()
                        actualOffers = view.findAll(ViewType.Button.self, where: { (try? $0.accessibilityIdentifier()) == "notifyMe" }).count
                    }
                }

                #expect(actual == expected)
                #expect(actualOffers == expectedOffers)
                #expect(isOfferOn)
                verify(announcements).announce(.value(expected)).called(.once)
                verify(announcements).announce(.any).called(.once)
                verify(riskService).requestNotificationPermission().called(.once)
            }
        }
    }
}

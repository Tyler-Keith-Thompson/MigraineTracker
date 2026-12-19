import Afluent
import AfluentTesting
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import HistoryBackfill
import KeySharing
import LocationService
import MigraineLog
import MigraineLogging
import MigrainePrediction
import MigraineRiskService
import Mockable
import PressureHistory
import SwiftUI
import Testing
import ViewInspector
@testable import HomeFeature
@testable import PressureUnits

// The migraine risk under the pressure. The barometer's sequence sends its continuation through
// `started` and the test never yields a reading, so the screen stays at "Reading the air pressure";
// the risk shows apart from that. The mocked risk service gives one risk and ends, and the screen
// shows it on the main actor after the hosting returns, so a test inspects until it shows
// (`wait(until:timeout:)`). See HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewRiskTests {
    @Test func withFewerThanFiveMigrainesHomeSaysHowManyMoreToLogAndOffersNoNotification() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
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
                        continuation.yield(.assessed([PainKind.migraine.category: .insufficientData(.migraines(remaining: 3))]))
                        continuation.finish()
                    }
                }
                // Not asked yet: the offer would show under a risk, but there is none.
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                let expectedTitle = "Log 3 more migraines and Headfront will start estimating your risk."
                var actualLabel: String?
                var actualShowsSymbol = true
                var actualShowsOffer = true

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    _ = try await started.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        let risk = try view.find(viewWithAccessibilityIdentifier: "migraineRisk")
                        actualLabel = try risk.accessibilityLabel().string()
                        actualShowsSymbol = (try? risk.find(ViewType.Image.self)) != nil
                        actualShowsOffer = (try? view.find(viewWithAccessibilityIdentifier: "notifyMe")) != nil
                    }
                }

                #expect(actualLabel == expectedTitle)
                #expect(!actualShowsSymbol)
                #expect(!actualShowsOffer)
                verify(riskService).notificationPermission().called(.never)
            }
        }
    }

    @Test func aRiskTheModelDecidesSaysItWasLearnedFromTheMigrainesLogged() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    AsyncStream { continuation in
                        continuation.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(probability: 0.6, migrainesLogged: 6))]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                let expectedTitle = "Moderate migraine risk"
                let expectedBasis = "Learned from the 6 migraines you've logged."

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    _ = try await started.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedTitle) }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        let risk = try view.find(viewWithAccessibilityIdentifier: "migraineRisk")
                        _ = try risk.find(text: expectedBasis)
                    }
                }
            }
        }
    }

    @Test func theRiskIsOneAccessibilityElementSayingTheLevelAndWhatDecidedIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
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
                        continuation.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(probability: 0.9, migrainesLogged: 6))]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                let expected = "High migraine risk for the next 24 hours. Learned from the 6 migraines you've logged."
                var actual: String?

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
                        actual = try view.find(viewWithAccessibilityIdentifier: "migraineRisk").accessibilityLabel().string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func noRecentWeatherSaysWhatTheRiskWaitsFor() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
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
                        continuation.yield(.assessed([PainKind.migraine.category: .noRecentWeather]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                let expected = "It shows once weather data for the last 3 hours is in."
                var actualOffers = 0

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    _ = try await started.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualOffers = view.findAll(ViewType.Button.self, where: { (try? $0.accessibilityIdentifier()) == "notifyMe" }).count
                    }
                }

                // The offer goes under a risk, so it waits for one.
                #expect(actualOffers == 0)
            }
        }
    }

    @Test func aRiskThatCannotBeWorkedOutSaysItTriesAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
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
                        continuation.yield(.unavailable)
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                let expected = "The risk couldn't be worked out. It tries again when new weather data comes in."

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    _ = try await started.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expected) }) != nil,
                        timeout: .seconds(5)
                    )
                }
            }
        }
    }

    @Test func aPersonNotYetAskedIsOfferedANotificationWithItsReason() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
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
                        continuation.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(probability: 0.9, migrainesLogged: 6))]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                let expectedReason = "Get a notification when the risk turns high, once a day at most."
                var actualLabel: String?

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
                        actualLabel = try view.find(viewWithAccessibilityIdentifier: "notifyMe").accessibilityLabel().string()
                    }
                }

                #expect(actualLabel == "Notify me when the migraine risk turns high")
                verify(riskService).requestNotificationPermission().called(.never)
            }
        }
    }

    @Test(arguments: [NotificationPermission.allowed, .denied])
    func aPersonWhoHasAnsweredIsNotOfferedANotification(permission: NotificationPermission) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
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
                        continuation.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(probability: 0.9, migrainesLogged: 6))]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { permission }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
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
                verify(riskService).notificationPermission().called(.once)
            }
        }
    }

    // The system asks once the button is tapped; whatever the answer, the offer goes and the risk stays.
    @Test func refusingTheNotificationTakesTheOfferAwayAndLeavesTheRisk() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.migraineLogStore.register { MockMigraineLogStore() }
                // Not asked yet, so loading the screen writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { MockWallClock() }
                Container.homeClock.register { AnyClock(TestClock()) }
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
                        continuation.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(probability: 0.9, migrainesLogged: 6))]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
                given(riskService).requestNotificationPermission().willProduce {
                    DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork()
                }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                let expectedReason = "Get a notification when the risk turns high, once a day at most."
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
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedReason) }) == nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        _ = try view.find(text: "High migraine risk")
                        actualOffers = view.findAll(ViewType.Button.self, where: { (try? $0.accessibilityIdentifier()) == "notifyMe" }).count
                    }
                }

                #expect(actualOffers == 0)
                verify(riskService).requestNotificationPermission().called(.once)
            }
        }
    }

    // A migraine logged here changes the count the model is fitted for, so the screen asks for the
    // risk again: once as it appears, and once after the log.
    @Test func loggingAMigraineWorksTheRiskOutAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for: it says the person was asked, and takes every write.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let (asked, ask) = AsyncStream<Void>.makeStream()
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    ask.yield()
                    return AsyncStream { $0.finish() }
                }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                let expectedWords = "Migraine logged at 3:42\u{202F}PM"

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    var asks = asked.makeAsyncIterator()
                    _ = try await started.execute()
                    _ = await asks.next()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    _ = await asks.next()
                }

                verify(riskService).risks().called(.exactly(2))
            }
        }
    }
}

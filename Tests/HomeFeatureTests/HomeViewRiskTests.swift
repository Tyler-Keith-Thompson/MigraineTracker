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
                        continuation.yield(.assessed([PainKind.migraine.category: .insufficientData(.migraines(remaining: 3))]))
                        continuation.finish()
                    }
                }
                // Not asked yet: the offer would show under a risk, but there is none.
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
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

    @Test func aRiskTheModelDecidesSaysHowSureItIsFromTheMigrainesLogged() async throws {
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
                // The match and how sure the risk is are in the details, opened here.
                Container.homeModel().showsDetails = true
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
                        continuation.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                            probability: 0.6,
                            median: 0.6,
                            interval: 0.6 ... 0.6,
                            usualProbability: 0.4,
                            migrainesLogged: 6
                        ))]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                let expectedTitle = "Moderate migraine risk"
                let expectedBasis = "How sure: strong pattern, from 6 migraines."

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
                        _ = try view.find(text: expectedBasis)
                    }
                }
            }
        }
    }

    @Test func underTheRiskTheMatchSaysWhichMigraineDaysTheForecastLooksLikeAndHowSureItIs() async throws {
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
                // The match and how sure the risk is are in the details, opened here.
                Container.homeModel().showsDetails = true
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
                let days = [
                    row([.pressureChangeNext12Hours: 1, .pressureLowNext24Hours: -1, .temperatureChangeNext6Hours: 1]),
                    row([.pressureChangeNext12Hours: -1, .pressureLowNext24Hours: -3, .temperatureChangeNext6Hours: -1]),
                    row([.pressureChangeNext12Hours: 2, .pressureLowNext24Hours: -2, .temperatureChangeNext6Hours: 0.5]),
                    row([.pressureChangeNext12Hours: -2, .pressureLowNext24Hours: 0, .temperatureChangeNext6Hours: -0.5])
                ]
                let front = row([.pressureChangeNext12Hours: -7.2, .pressureLowNext24Hours: -12, .temperatureChangeNext6Hours: -5])
                let episode = row([.pressureChangeNext12Hours: -7, .pressureLowNext24Hours: -11.5, .temperatureChangeNext6Hours: -4.8])
                let matched = try [1_797_300_000.0, 1_797_000_000].map { start in
                    try #require(EpisodeMatch(start: Date(timeIntervalSince1970: start), values: episode, now: front, ordinaryDays: days))
                }
                let match = MigraineMatch.compared(MatchComparison(episodes: matched))
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    AsyncStream { continuation in
                        continuation.yield(.assessed([PainKind.migraine.category: .risk(MigraineRisk(
                            probability: 0.35,
                            median: 0.35,
                            interval: 0.05 ... 0.6,
                            usualProbability: 0.1,
                            migrainesLogged: 2,
                            match: match
                        ))]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                let expectedTitle = "High migraine risk"
                let expectedMatch = "The forecast looks like the days of your 2 migraines: pressure falling 0.35 inHg to a low within a day, "
                    + "temperature dropping over the next 6 hours, pressure falling 0.21 inHg over the next 12 hours."
                let expectedCertainty = "How sure: too early to tell; 2 migraines are not a pattern yet."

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
                        _ = try view.find(text: expectedMatch)
                        _ = try view.find(text: expectedCertainty)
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
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                let expected = "High migraine risk for the next 24 hours. "
                    + "Headfront needs a few more days of logging to compare the forecast with your migraine days. "
                    + "How sure: strong pattern, from 6 migraines."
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

    // Migraines too close together for any ordinary day: the risk's reason says so, under the badge
    // and to VoiceOver, and never that more logging will bring a comparison.
    @Test func migrainesTooCloseTogetherToCompareSayWhyRatherThanAskingForMoreLogging() async throws {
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
                        ).matching(.tooCloseTogether))]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                let expectedSummary = "Your migraines come too close together to compare with other days."
                let expected = "High migraine risk for the next 24 hours. "
                    + "Your migraines come too close together for Headfront to find enough days without one to compare the forecast with. "
                    + "How sure: strong pattern, from 6 migraines."
                var actual: String?
                var actualSummary: String?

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
                        actualSummary = try view.find(text: expectedSummary).string()
                    }
                }

                #expect(actual == expected)
                #expect(actualSummary == expectedSummary)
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
                        continuation.yield(.assessed([PainKind.migraine.category: .noRecentWeather]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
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
                        continuation.yield(.unavailable)
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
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
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                let expectedReason = "Let Headfront ask how you are when your risk is high, once a day at most."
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

                #expect(actualLabel == "Let Headfront ask when your migraine risk is high")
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
                given(riskService).notificationPermission().willProduce { DeferredTask { permission }.eraseToAnyUnitOfWork() }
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
                Container.announcementService.useProduction()
                let expectedReason = "Let Headfront ask how you are when your risk is high, once a day at most."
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
                Container.weatherForecastService.register { MockWeatherForecastService() }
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
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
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
                let (asked, ask) = AsyncStream<Void>.makeStream()
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    ask.yield()
                    return AsyncStream { $0.finish() }
                }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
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

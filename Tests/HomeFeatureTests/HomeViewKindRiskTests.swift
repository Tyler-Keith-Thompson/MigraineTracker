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
import MigrainePrediction
import MigraineRiskService
import Mockable
import PressureHistory
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature
@testable import PressureUnits

// The risk of each kind of pain under the pressure: the main kind's in large type, and a line for
// each other kind logged. The barometer's sequence sends its continuation through
// `started` and the test never yields a reading, so the screen stays at "Reading the air pressure";
// the risk shows apart from that. The mocked risk service gives one risk and ends, and the screen
// shows it on the main actor after the hosting returns, so a test inspects until it shows
// (`wait(until:timeout:)`). See HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewKindRiskTests {
    // Joint pain is the main kind: its risk is the large one, and the migraine and the headache, both
    // logged, get a line each, in the kinds' order, the migraine first.
    @Test func theMainKindsRiskIsLargeAndEachOtherKindLoggedGetsALineUnderIt() async throws {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKindRiskTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The barometer's line and the other kinds' risks are in the details, opened here.
                Container.homeModel().showsDetails = true
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.jointPain(.knees))
                Container.mainPainKindPreference.register { mainKind }
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    AsyncStream { continuation in
                        continuation.yield(.assessed([
                            PainKind.headache.category: .noRecentWeather,
                            PainKind.jointPain(nil).category: .risk(MigraineRisk(
                                probability: 0.9,
                                median: 0.9,
                                interval: 0.9 ... 0.9,
                                usualProbability: 0.4,
                                migrainesLogged: 9
                            )),
                            PainKind.migraine.category: .insufficientData(.migraines(remaining: 2))
                        ]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                let expectedMain = "High joint pain risk for the next 24 hours. "
                    + "Headfront needs a few more days of logging to compare the forecast with your joint pain days. "
                    + "How sure: strong pattern, from 9 episodes of joint pain."
                let expectedOthers: [String] = [
                    "Log 2 more migraines to see your migraine risk.",
                    "Your headache risk shows once weather data for the last 3 hours is in."
                ]
                var actualMain: String?
                var actualOthers: [String] = []

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    _ = try await started.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "High joint pain risk") }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualMain = try view.find(viewWithAccessibilityIdentifier: "migraineRisk").accessibilityLabel().string()
                        actualOthers = try view.findAll(where: { (try? $0.accessibilityIdentifier()) == "otherKindRisk" })
                            .map { try $0.accessibilityLabel().string() }
                    }
                }

                #expect(actualMain == expectedMain)
                #expect(actualOthers == expectedOthers)
            }
        }
    }

    // Back pain is the main kind and has never been logged: five to go, in large type; the migraines
    // logged have a risk, which goes under it.
    @Test func aMainKindNeverLoggedSaysHowManyToLogAboveTheKindsLogged() async throws {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKindRiskTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The barometer's line and the other kinds' risks are in the details, opened here.
                Container.homeModel().showsDetails = true
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.backPain)
                Container.mainPainKindPreference.register { mainKind }
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce {
                    AsyncStream { continuation in
                        continuation.yield(.assessed([
                            PainKind.migraine.category: .risk(MigraineRisk(
                                probability: 0.2,
                                median: 0.2,
                                interval: 0.2 ... 0.2,
                                usualProbability: 0.4,
                                migrainesLogged: 6
                            ))
                        ]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                let expectedMain = "Log your first episode of back pain and Headfront will start estimating your risk."
                let expectedOthers: [String] = ["Low migraine risk for the next 24 hours."]
                var actualMain: String?
                var actualOthers: [String] = []

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    _ = try await started.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Low migraine risk") }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualMain = try view.find(viewWithAccessibilityIdentifier: "migraineRisk").accessibilityLabel().string()
                        actualOthers = try view.findAll(where: { (try? $0.accessibilityIdentifier()) == "otherKindRisk" })
                            .map { try $0.accessibilityLabel().string() }
                    }
                }

                #expect(actualMain == expectedMain)
                #expect(actualOthers == expectedOthers)
            }
        }
    }

    // Migraines alone: the screen is as it was before the other kinds.
    @Test func withOnlyTheMainKindLoggedNoOtherLineShows() async throws {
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewKindRiskTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The barometer's line and the other kinds' risks are in the details, opened here.
                Container.homeModel().showsDetails = true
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
                        continuation.yield(.assessed([
                            PainKind.migraine.category: .risk(MigraineRisk(
                                probability: 0.6,
                                median: 0.6,
                                interval: 0.6 ... 0.6,
                                usualProbability: 0.4,
                                migrainesLogged: 6
                            ))
                        ]))
                        continuation.finish()
                    }
                }
                given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.announcementService.useProduction()
                let expectedMain = "Moderate migraine risk for the next 24 hours. "
                    + "Headfront needs a few more days of logging to compare the forecast with your migraine days. "
                    + "How sure: strong pattern, from 6 migraines."
                let expectedOthers: [String] = []
                var actualMain: String?
                var actualOthers: [String] = []

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    _ = try await started.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Moderate migraine risk") }) != nil,
                        timeout: .seconds(5)
                    )

                    try await sut.inspection.inspect { view in
                        actualMain = try view.find(viewWithAccessibilityIdentifier: "migraineRisk").accessibilityLabel().string()
                        actualOthers = try view.findAll(where: { (try? $0.accessibilityIdentifier()) == "otherKindRisk" })
                            .map { try $0.accessibilityLabel().string() }
                    }
                }

                #expect(actualMain == expectedMain)
                #expect(actualOthers == expectedOthers)
            }
        }
    }
}

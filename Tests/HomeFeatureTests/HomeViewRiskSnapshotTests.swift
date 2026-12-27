import Afluent
import AfluentTesting
import Announcements
import BarometerService
import BazelSnapshotTesting
import Clocks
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
import PressureUnits
import RiskWords
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import ViewInspector
import WeatherHistory
@testable import HomeFeature

// The migraine risk under the trend, in light and dark, at the smallest text size and the largest
// accessibility one: on the whole screen, and on its own in each state. See HomeViewSnapshotTests.swift
// for the traits each sets and why these need no serial executor.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HomeViewRiskSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func homeViewShowingAHighRiskWithTheOffer(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_320)
            let history = [
                PressureReading(
                    pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-24 * 3_600),
                    source: .weather
                ),
                PressureReading(
                    pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: now, source: .weather)
            ]
            let reading = PressureReading(pressure: Measurement(value: 101.325, unit: .kilopascals), timestamp: now, source: .barometer)
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let saved = SingleValueSubject<Void>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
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
            let defaults = try #require(UserDefaults(suiteName: "HomeViewRiskSnapshotTests.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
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
            Container.storedWeatherReadings.useProduction()

            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            Container.announcementService.useProduction()
            let sut = HomeView()
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            let continuation = try await started.execute()
            continuation.yield(reading)
            try await saved.execute()
            // The trend shows once the history is read, and the risk and its offer once the service and
            // the permission answer, each apart from the readings.
            let inspection = sut.inspection
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(where: { (try? $0.accessibilityLabel().string())?.hasPrefix("Pressure falling") == true })
                    _ = try view.find(viewWithAccessibilityIdentifier: "notifyMe")
                }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPhone13,
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func homeViewShowingTheMainKindsRiskAndALineForEachOtherKind(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_320)
            let history = [
                PressureReading(
                    pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-24 * 3_600),
                    source: .weather
                ),
                PressureReading(
                    pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: now, source: .weather)
            ]
            let reading = PressureReading(pressure: Measurement(value: 101.325, unit: .kilopascals), timestamp: now, source: .barometer)
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let saved = SingleValueSubject<Void>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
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
            // The other kinds' risks and the barometer's line are in the details, opened here.
            Container.homeModel().showsDetails = true
            let defaults = try #require(UserDefaults(suiteName: "HomeViewRiskSnapshotTests.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
            let riskService = MockMigraineRiskService()
            given(riskService).risks().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.assessed([
                        PainKind.jointPain(nil).category: .risk(MigraineRisk(
                            probability: 0.9,
                            median: 0.9,
                            interval: 0.9 ... 0.9,
                            usualProbability: 0.4,
                            migrainesLogged: 9
                        )),
                        PainKind.migraine.category: .insufficientData(.migraines(remaining: 2)),
                        PainKind.headache.category: .risk(MigraineRisk(
                            probability: 0.6,
                            median: 0.6,
                            interval: 0.6 ... 0.6,
                            usualProbability: 0.4,
                            migrainesLogged: 7
                        ))
                    ]))
                    continuation.finish()
                }
            }
            given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.denied }.eraseToAnyUnitOfWork() }
            Container.migraineRiskService.register { riskService }
            Container.dataKeySharing.register { MockDataKeySharing() }
            Container.hunchStore.useProduction()
            Container.storedWeatherReadings.useProduction()

            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.pressureUnitPreference.register { unitPreference }
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.jointPain(.knees))
            Container.mainPainKindPreference.register { mainKind }
            Container.announcementService.useProduction()
            let sut = HomeView()
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            let continuation = try await started.execute()
            continuation.yield(reading)
            try await saved.execute()
            // The trend shows once the history is read, and the risks once the service answers, each
            // apart from the readings. The person refused notifications, so no offer shows.
            let inspection = sut.inspection
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(where: { (try? $0.accessibilityLabel().string())?.hasPrefix("Pressure falling") == true })
                    _ = try view.find(text: "Moderate headache risk")
                }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPhone13,
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func homeViewBeforeTheModelFits(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_320)
            let history = [
                PressureReading(
                    pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-24 * 3_600),
                    source: .weather
                ),
                PressureReading(
                    pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(-3 * 3_600),
                    source: .weather
                ),
                PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: now, source: .weather)
            ]
            let reading = PressureReading(pressure: Measurement(value: 101.325, unit: .kilopascals), timestamp: now, source: .barometer)
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let saved = SingleValueSubject<Void>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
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
            let defaults = try #require(UserDefaults(suiteName: "HomeViewRiskSnapshotTests.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
            let riskService = MockMigraineRiskService()
            given(riskService).risks().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.assessed([PainKind.migraine.category: .insufficientData(.migraines(remaining: 3))]))
                    continuation.finish()
                }
            }
            given(riskService).notificationPermission().willProduce { DeferredTask { NotificationPermission.undecided }.eraseToAnyUnitOfWork() }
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
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            let continuation = try await started.execute()
            continuation.yield(reading)
            try await saved.execute()
            // The trend shows once the history is read, and how many more migraines to log once the
            // service answers, each apart from the readings; no offer goes under it.
            let inspection = sut.inspection
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(where: { (try? $0.accessibilityLabel().string())?.hasPrefix("Pressure falling") == true })
                    _ = try view.find(text: "Log 3 more migraines and Headfront will start estimating your risk.")
                }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPhone13,
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }

    // The risk on its own, at the width it has on an iPhone 13 and the height it needs, so the largest
    // text size shows all of it rather than what fits above the fold.
    // The owner's case among them: two migraines, a front ahead that looks like both their days, and
    // an interval too wide to say more (MigraineMatchSentenceTests builds the same match).
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func theRiskInEachState(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) throws {
        func row(_ values: [WindowFeature: Double]) -> [Double?] { WindowFeature.allCases.map { values[$0] } }
        let days = [
            row([.pressureChangeNext12Hours: 1, .pressureLowNext24Hours: -1, .temperatureChangeNext6Hours: 1]),
            row([.pressureChangeNext12Hours: -1, .pressureLowNext24Hours: -3, .temperatureChangeNext6Hours: -1]),
            row([.pressureChangeNext12Hours: 2, .pressureLowNext24Hours: -2, .temperatureChangeNext6Hours: 0.5]),
            row([.pressureChangeNext12Hours: -2, .pressureLowNext24Hours: 0, .temperatureChangeNext6Hours: -0.5])
        ]
        let front = row([.pressureChangeNext12Hours: -7.2, .pressureLowNext24Hours: -12, .temperatureChangeNext6Hours: -5])
        let episode = row([.pressureChangeNext12Hours: -7, .pressureLowNext24Hours: -11.5, .temperatureChangeNext6Hours: -4.8])
        let rising = row([.pressureChangeNext12Hours: 3, .pressureLowNext24Hours: 0, .temperatureChangeNext6Hours: 2])
        let matched = try [1_797_300_000.0, 1_797_000_000].map { start in
            try #require(EpisodeMatch(start: Date(timeIntervalSince1970: start), values: episode, now: front, ordinaryDays: days))
        }
        let unmatched = try [1_797_300_000.0, 1_797_000_000].map { start in
            try #require(EpisodeMatch(start: Date(timeIntervalSince1970: start), values: episode, now: rising, ordinaryDays: days))
        }
        let states: [String: MigraineRiskView] = [
            "forecastMatchTooEarly": MigraineRiskView(
                label: MigraineRiskLabel(
                    MigraineRisk(
                        probability: 0.3,
                        median: 0.3,
                        interval: 0.05 ... 0.6,
                        usualProbability: 0.1,
                        migrainesLogged: 2,
                        match: .compared(MatchComparison(episodes: matched))
                    ),
                    of: .migraine,
                    unit: .inchesOfMercury,
                    locale: Locale(identifier: "en_US")
                ),
                kind: .migraine,
                offerNamesAKind: true,
                offer: .none,
                isUpdating: false,
                inFull: false
            ) {} dismiss: {},
            "nothingMatches": MigraineRiskView(
                label: MigraineRiskLabel(
                    MigraineRisk(
                        probability: 0.08,
                        median: 0.08,
                        interval: 0.02 ... 0.2,
                        usualProbability: 0.1,
                        migrainesLogged: 2,
                        match: .compared(MatchComparison(episodes: unmatched))
                    ),
                    of: .migraine,
                    unit: .inchesOfMercury,
                    locale: Locale(identifier: "en_US")
                ),
                kind: .migraine,
                offerNamesAKind: true,
                offer: .none,
                isUpdating: false,
                inFull: false
            ) {} dismiss: {},
            "highWithOffer": MigraineRiskView(
                label: MigraineRiskLabel(
                    MigraineRisk(probability: 0.9, median: 0.9, interval: 0.9 ... 0.9, usualProbability: 0.4, migrainesLogged: 6),
                    of: .migraine,
                    unit: .inchesOfMercury,
                    locale: Locale(identifier: "en_US")
                ),
                kind: .migraine,
                offerNamesAKind: true,
                offer: .shown,
                isUpdating: false,
                inFull: false
            ) {} dismiss: {},
            "updating": MigraineRiskView(
                label: MigraineRiskLabel(
                    MigraineRisk(probability: 0.2, median: 0.2, interval: 0.2 ... 0.2, usualProbability: 0.4, migrainesLogged: 8),
                    of: .migraine,
                    unit: .inchesOfMercury,
                    locale: Locale(identifier: "en_US")
                ),
                kind: .migraine,
                offerNamesAKind: false,
                offer: .none,
                isUpdating: true,
                inFull: false
            ) {} dismiss: {},
            "model": MigraineRiskView(
                label: MigraineRiskLabel(
                    MigraineRisk(probability: 0.2, median: 0.2, interval: 0.2 ... 0.2, usualProbability: 0.4, migrainesLogged: 8),
                    of: .migraine,
                    unit: .inchesOfMercury,
                    locale: Locale(identifier: "en_US")
                ),
                kind: .migraine,
                offerNamesAKind: true,
                offer: .none,
                isUpdating: false,
                inFull: false
            ) {} dismiss: {},
            "firstMigraine": MigraineRiskView(
                label: MigraineRiskLabel(InsufficientData.migraines(remaining: 1), of: .migraine),
                kind: .migraine,
                offerNamesAKind: true,
                offer: .none,
                isUpdating: false,
                inFull: false
            ) {} dismiss: {},
            "threeMoreMigraines": MigraineRiskView(
                label: MigraineRiskLabel(InsufficientData.migraines(remaining: 3), of: .migraine),
                kind: .migraine,
                offerNamesAKind: true,
                offer: .none,
                isUpdating: false,
                inFull: false
            ) {} dismiss: {},
            "migraineHours": MigraineRiskView(
                label: MigraineRiskLabel(InsufficientData.migraineHours, of: .migraine),
                kind: .migraine,
                offerNamesAKind: true,
                offer: .none,
                isUpdating: false,
                inFull: false
            ) {} dismiss: {},
            "noRecentWeather": MigraineRiskView(
                label: .noRecentWeather(of: .migraine),
                kind: .migraine,
                offerNamesAKind: true,
                offer: .none,
                isUpdating: false,
                inFull: false
            ) {} dismiss: {},
            "jointPainWithOtherKinds": MigraineRiskView(
                label: MigraineRiskLabel(
                    MigraineRisk(probability: 0.9, median: 0.9, interval: 0.9 ... 0.9, usualProbability: 0.4, migrainesLogged: 9),
                    of: .jointPain(nil),
                    unit: .inchesOfMercury,
                    locale: Locale(identifier: "en_US")
                ),
                kind: .jointPain(nil),
                offerNamesAKind: false,
                offer: .shown,
                isUpdating: false,
                inFull: false
            ) {} dismiss: {}
        ]

        for name in states.keys.sorted() {
            let sut = try #require(states[name])
                .frame(width: 358)
                .padding(16)
                .background(Color(uiColor: .systemBackground))
                .environment(\.colorScheme, colorScheme)
                .environment(\.dynamicTypeSize, dynamicTypeSize)

            assertBazelSnapshot(
                of: sut,
                as: .image(
                    perceptualPrecision: 0.98,
                    layout: .sizeThatFits,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(name)-\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }
}

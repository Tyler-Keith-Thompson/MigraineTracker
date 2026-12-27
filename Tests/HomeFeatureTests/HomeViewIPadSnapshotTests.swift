import Afluent
import AfluentTesting
import Announcements
import BarometerService
import BazelSnapshotTesting
import Clocks
import DependencyInjection
import DesignSystem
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
import PressureUnits
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import ViewInspector
import WeatherHistory
@testable import HomeFeature

// The home screen on an iPad, in a regular width: the weather's pressure alone, as an iPad has no
// barometer, over the day's curve filling the screen with its words (the forecast's dashes and its
// low when the forecast is read), or, before the weather fill stores a reading, that it waits for the
// weather; under it the risk's card beside the details' card, open, one over the other at the
// accessibility sizes, and the pinned button at the readable width, in light and dark, at the
// smallest text size and the largest accessibility one. See
// HomeViewSnapshotTests.swift for the traits each sets and why these need no serial executor; this
// sets the horizontal size class too, and the device name the app's root sets on an iPad.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HomeViewIPadSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func homeViewOnAnIPadShowingTheWeatherBesideTheRisk(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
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
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willProduce {
                PressureReadings { continuation in _ = try? started.send(continuation) }
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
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
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now.addingTimeInterval(60))
            Container.migraineLogClock.register { wallClock }
            Container.homeClock.register { AnyClock(TestClock()) }
            Container.homeModel.useProduction()
            // The other kinds' risks and the barometer's line are in the details, opened here.
            Container.homeModel().showsDetails = true
            let defaults = try #require(UserDefaults(suiteName: "HomeViewIPadSnapshotTests.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
            let riskService = MockMigraineRiskService()
            given(riskService).risks().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.assessed([
                        PainKind.migraine.category: .risk(MigraineRisk(
                            probability: 0.9,
                            median: 0.9,
                            interval: 0.9 ... 0.9,
                            usualProbability: 0.4,
                            migrainesLogged: 9
                        )),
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
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            Container.announcementService.useProduction()
            let sut = HomeView()
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .environment(\.deviceName, "iPad")
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.horizontalSizeClass = .regular
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 1_194, height: 834)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            // An iPad's barometer readings end before their first: it has none.
            let continuation = try await started.execute()
            continuation.finish(throwing: .unavailable)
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
                    on: .iPadPro11(.landscape),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.horizontalSizeClass = .regular
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func homeViewOnAnIPadShowingTheForecastUnderTheTrendBesideTheRisk(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_320)
            let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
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
                PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: now, source: .weather, location: place)
            ]
            // 6.8 hPa, 0.20 inHg, below the newest reading by 3:42 AM the next day.
            let forecast = WeatherForecast(readings: [(1, 1_012.0), (12, 1_006.45), (24, 1_008.0)].map { offset, pressure in
                PressureReading(
                    pressure: Measurement(value: pressure, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(Double(offset) * 3_600),
                    source: .forecast,
                    location: place
                )
            })
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { forecast }.eraseToAnyUnitOfWork()
            }
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willProduce {
                PressureReadings { continuation in _ = try? started.send(continuation) }
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register { historyStore }
            Container.locationService.register { MockLocationService() }
            Container.weatherForecastService.register { forecastService }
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
            given(wallClock).now.willReturn(now.addingTimeInterval(60))
            Container.migraineLogClock.register { wallClock }
            Container.homeClock.register { AnyClock(TestClock()) }
            Container.homeModel.useProduction()
            // The other kinds' risks and the barometer's line are in the details, opened here.
            Container.homeModel().showsDetails = true
            let defaults = try #require(UserDefaults(suiteName: "HomeViewIPadSnapshotTests.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
            let riskService = MockMigraineRiskService()
            given(riskService).risks().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.assessed([
                        PainKind.migraine.category: .risk(MigraineRisk(
                            probability: 0.9,
                            median: 0.9,
                            interval: 0.9 ... 0.9,
                            usualProbability: 0.4,
                            migrainesLogged: 9
                        )),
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
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            Container.announcementService.useProduction()
            // At the accessibility sizes the day ahead sits below an iPad's screen, under the reading
            // and the trend, so the window there is as tall as what scrolls.
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 3_000 : 834
            let sut = HomeView()
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .environment(\.deviceName, "iPad")
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.horizontalSizeClass = .regular
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 1_194, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            // An iPad's barometer readings end before their first: it has none.
            let continuation = try await started.execute()
            continuation.finish(throwing: .unavailable)
            // The trend shows once the history is read, and the risks once the service answers, each
            // apart from the readings. The person refused notifications, so no offer shows.
            let inspection = sut.inspection
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(where: { (try? $0.accessibilityLabel().string())?.hasPrefix("Pressure falling") == true })
                    _ = try view.find(viewWithAccessibilityIdentifier: "pressureOutlook")
                    _ = try view.find(text: "Moderate headache risk")
                }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(
                        safeArea: ViewImageConfig.iPadPro11(.landscape).safeArea,
                        size: CGSize(width: 1_194, height: height),
                        traits: ViewImageConfig.iPadPro11(.landscape).traits
                    ),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.horizontalSizeClass = .regular
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func homeViewOnAnIPadWaitingForTheWeatherBesideTheRisk(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let now = Date(timeIntervalSince1970: 1_797_349_320)
            // The weather fill hasn't stored a reading yet.
            let history: [PressureReading] = []
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willProduce {
                PressureReadings { continuation in _ = try? started.send(continuation) }
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { history }.eraseToAnyUnitOfWork() }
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
            let wallClock = MockWallClock()
            given(wallClock).now.willReturn(now.addingTimeInterval(60))
            Container.migraineLogClock.register { wallClock }
            Container.homeClock.register { AnyClock(TestClock()) }
            Container.homeModel.useProduction()
            // The other kinds' risks and the barometer's line are in the details, opened here.
            Container.homeModel().showsDetails = true
            let defaults = try #require(UserDefaults(suiteName: "HomeViewIPadSnapshotTests.\(UUID().uuidString)"))
            Container.homeDefaults.register { defaults }
            let riskService = MockMigraineRiskService()
            given(riskService).risks().willProduce {
                AsyncStream { continuation in
                    continuation.yield(.assessed([
                        PainKind.migraine.category: .risk(MigraineRisk(
                            probability: 0.9,
                            median: 0.9,
                            interval: 0.9 ... 0.9,
                            usualProbability: 0.4,
                            migrainesLogged: 9
                        )),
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
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            Container.announcementService.useProduction()
            let sut = HomeView()
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    .environment(\.deviceName, "iPad")
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.horizontalSizeClass = .regular
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 1_194, height: 834)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            // An iPad's barometer readings end before their first: it has none.
            let continuation = try await started.execute()
            continuation.finish(throwing: .unavailable)
            // The history answers with no weather reading, and the risks show once the service
            // answers, apart from the readings. The person refused notifications, so no offer shows.
            let inspection = sut.inspection
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(text: "Waiting for the weather")
                    _ = try view.find(text: "Moderate headache risk")
                }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: .iPadPro11(.landscape),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.horizontalSizeClass = .regular
                        traits.preferredContentSizeCategory = UIContentSizeCategory(dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }
}

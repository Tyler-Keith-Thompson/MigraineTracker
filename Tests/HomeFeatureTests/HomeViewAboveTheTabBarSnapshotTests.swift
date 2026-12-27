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
import LocationService
import MigraineLog
import MigraineLogging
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

// Home at the smallest and the largest accessibility text sizes with the room it has in the app: the tab
// bar is RootFeature's, which this module can't import, so an empty inset as tall as the bar stands in
// for it. Without it the screen looks to have more room than a person sees, enough to hide that the
// words after a tap are cut. The whole confirmation and the whole Undo have to show. See
// HomeViewMigraineLogSnapshotTests.swift for the traits each sets and how each waits.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HomeViewAboveTheTabBarSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.accessibility1, .accessibility5])
    func homeViewAtRestAboveTheTabBar(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let reading = PressureReading(
                pressure: Measurement(value: 101.325, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                source: .barometer
            )
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let saved = SingleValueSubject<Void>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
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
            let defaults = try #require(UserDefaults(suiteName: "HomeViewAboveTheTabBarSnapshotTests.\(UUID().uuidString)"))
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
            // The bar's own height at each size: its names stop growing once they no longer fit side by side.
            let tabBarHeight: CGFloat = dynamicTypeSize == .accessibility1 ? 86 : 78

            let sut = HomeView()
            let controller = UIHostingController(
                rootView: sut
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: tabBarHeight) }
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
            try await sut.inspection.inspect { view in
                _ = try view.find(text: "29.92")
            }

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

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.accessibility1, .accessibility5])
    func homeViewConfirmingAMigraineAboveTheTabBar(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let reading = PressureReading(
                pressure: Measurement(value: 101.325, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_349_320),
                source: .barometer
            )
            let started = SingleValueSubject<PressureReadings.Continuation>()
            let saved = SingleValueSubject<Void>()
            let barometerService = MockBarometerService()
            given(barometerService).readings().willReturn(PressureReadings { continuation in _ = try? started.send(continuation) })
            let historyStore = MockPressureHistoryStore()
            given(historyStore).revision.willReturn(0)
            given(historyStore).readings(in: .any).willProduce { _ in DeferredTask { [PressureReading]() }.eraseToAnyUnitOfWork() }
            given(historyStore).append(.any).willProduce { _ in DeferredTask { try saved.send() }.eraseToAnyUnitOfWork() }
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register { historyStore }
            let locationService = MockLocationService()
            given(locationService).currentLocation().willProduce {
                DeferredTask<LocationService::Coordinate> { throw LocationError.notAuthorized }.eraseToAnyUnitOfWork()
            }
            Container.locationService.register { locationService }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
            given(migraineLog).append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
            Container.migraineLogStore.register { migraineLog }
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
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_440))
            Container.migraineLogClock.register { clock }
            Container.homeClock.register { AnyClock(TestClock()) }
            Container.homeModel.useProduction()
            let defaults = try #require(UserDefaults(suiteName: "HomeViewAboveTheTabBarSnapshotTests.\(UUID().uuidString)"))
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
            let words = "Migraine logged at 3:44\u{202F}PM"

            // The bar's own height at each size: its names stop growing once they no longer fit side by side.
            let tabBarHeight: CGFloat = dynamicTypeSize == .accessibility1 ? 86 : 78

            let sut = HomeView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .safeAreaInset(edge: .bottom, spacing: 0) { Color.clear.frame(height: tabBarHeight) }
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                    // The screen scrolls to what a tap opens or logs in withAnimation, which disablesAnimations
                    // leaves running, so a picture taken mid-scroll depends on how fast the machine draws (on CI
                    // the joint pain question was caught partway). With no animation the tap lands at once.
                    .transaction { transaction in
                        transaction.disablesAnimations = true
                        transaction.animation = nil
                    }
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
            try await sut.inspection.inspect { view in
                try view.find(button: "I have a migraine").tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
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
}

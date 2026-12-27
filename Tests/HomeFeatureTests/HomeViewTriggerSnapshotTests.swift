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

// "Anything that came before it?" after a tap on "I have a migraine" and one on Stress, saved, in
// light and dark, at the smallest text size and the largest accessibility one; see
// HomeViewMigraineLogSnapshotTests.swift for how the screen is set up and waited for.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HomeViewTriggerSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func homeViewAskingWhatCameBefore(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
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
            given(migraineLog)
                .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                .updateTriggers(of: .any, to: .any).willProduce { _, _ in DeferredTask {}.eraseToAnyUnitOfWork() }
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
            let defaults = try #require(UserDefaults(suiteName: "HomeViewTriggerSnapshotTests.\(UUID().uuidString)"))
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
            // At the accessibility sizes the toggles run on below the screen, so the window is as tall
            // as what scrolls and the image holds every one of them.
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 5_200 : 844

            let sut = HomeView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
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
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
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
            try await sut.inspection.inspect { view in
                try view.find(button: "Stress").tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in
                    // Shown only once the save has ended; the toggles are off until then.
                    _ = try view.find(viewWithAccessibilityIdentifier: "triggersSaved")
                    guard try view.find(button: "Stress").accessibilityTraits().contains(.isSelected),
                          try !view.find(button: "Stress").isDisabled() else { throw CancellationError() }
                }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: CGSize(width: 390, height: height), traits: .init()),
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

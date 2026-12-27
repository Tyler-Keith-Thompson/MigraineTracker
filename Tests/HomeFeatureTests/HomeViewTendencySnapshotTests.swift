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

// The trend under the pressure, in light and dark, at the smallest text size and the largest
// accessibility one. See HomeViewSnapshotTests.swift for the traits each sets and why these need no
// serial executor; the unknown trend shows in its snapshots of a reading.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HomeViewTendencySnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func homeViewShowingAFallingTrend(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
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
            let defaults = try #require(UserDefaults(suiteName: "HomeViewTendencySnapshotTests.\(UUID().uuidString)"))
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
            // The trend shows once the history is read, which runs apart from the readings.
            let inspection = sut.inspection
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(where: { (try? $0.accessibilityLabel().string())?.hasPrefix("Pressure falling") == true })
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
}

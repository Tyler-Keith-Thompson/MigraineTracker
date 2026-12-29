import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import BazelSnapshotTesting
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import PressureHistory
import PressureUnits
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// "Your log" once the toggles of the middle of three migraines couldn't be opened, the words in its
// row. Set up as HistoryLogConfirmationSnapshotTests.swift.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HistoryLogTriggerFailureSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func historyLogTriggersNotOpened(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
            // Three days running, oldest first.
            let stored = LockIsolated((0 ..< 3).map { day in
                MigraineEntry(start: Date(timeIntervalSince1970: 1_797_176_520 + Double(day) * 86_400))
            })
            let isReadable = LockIsolated(true)
            let asked = SingleValueSubject<Void>()
            let migraineLog = MockMigraineLogStore()
            given(migraineLog)
                .entries(in: .any).willProduce { _ in
                    DeferredTask {
                        try? asked.send()
                        guard isReadable.value else { throw MigraineLogError.cannotFetch }
                        return stored.value
                    }.eraseToAnyUnitOfWork()
                }
                .remove(.any).willProduce { entry in
                    DeferredTask { stored.withValue { $0.removeAll { $0.id == entry.id } } }.eraseToAnyUnitOfWork()
                }
                .updateKind(of: .any, to: .any).willProduce { entry, kind in
                    DeferredTask {
                        stored.withValue { $0 = $0.map { $0.id == entry.id ? $0.replacingKind(with: kind) : $0 } }
                    }.eraseToAnyUnitOfWork()
                }
                .updateTriggers(of: .any, to: .any).willProduce { entry, triggers in
                    DeferredTask {
                        stored.withValue { $0 = $0.map { $0.id == entry.id ? $0.replacingTriggers(with: triggers) : $0 } }
                    }.eraseToAnyUnitOfWork()
                }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
            Container.migraineLogStore.register { migraineLog }
            // Not asked yet, so the screen showing writes nothing to Health.
            let healthService = MockHealthService()
            given(healthService)
                .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.healthWriteQueue.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.migraineLogClock.register { clock }
            Container.historyClock.register { AnyClock(TestClock()) }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            Container.airQualityForecastService.register { MockAirQualityForecastService() }
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            Container.barometerService.register { barometerService }
            // Migraine, the kind "Add a migraine here" adds.
            let mainKind = MockMainPainKindPreference()
            given(mainKind).kind.willReturn(.migraine)
            Container.mainPainKindPreference.register { mainKind }
            Container.pressureHistoryStore.register { historyStore }
            Container.pressureUnitPreference.register { unitPreference }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            Container.announcementService.useProduction()
            let label = "Add what came before the migraine of Monday, December 14, 2026 at 3:42\u{202F}PM"
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 6_000 : 1_200

            let sut = HistoryView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.dynamicTypeSize, dynamicTypeSize)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                    // A deleted row slides away in an animation of the list's own, which no transaction out
                    // here stops, so a picture catches it partway; under Reduce Motion it goes at once.
                    // SwiftUI's accessibilityReduceMotion can only be read; this is the key it reads.
                    .environment(\._accessibilityReduceMotion, true)
                    .transaction { $0.disablesAnimations = true }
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
            // The log is pushed from its row; UIKit's animations off, so the push lands at once.
            UIView.setAnimationsEnabled(false)
            defer { UIView.setAnimationsEnabled(true) }
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in
                    try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                    _ = try view.find(viewWithAccessibilityLabel: label)
                }) != nil,
                timeout: .seconds(60)
            )
            isReadable.setValue(false)
            try await sut.inspection.inspect { view in
                try view.find(viewWithAccessibilityLabel: label).button().tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "entryTriggersFailure") }) != nil,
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

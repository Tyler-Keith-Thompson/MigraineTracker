import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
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
import SwiftUI
import Testing
import UIKit
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// The row of an entry whose new time moves it down the log, scrolled into view with what it says. In a
// window of the test host's scene, as only a real scroll view scrolls.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HistoryLogScrollTests {
    @Test func aChangeOfTimeThatMovesTheRowOutOfSightScrollsToIt() async throws {
        try await withTestContainer {
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
            // Eight days running, oldest first, more than the window shows at once.
            let stored = LockIsolated((0 ..< 8).map { day in
                MigraineEntry(start: Date(timeIntervalSince1970: 1_796_744_520 + Double(day) * 86_400))
            })
            let asked = SingleValueSubject<Void>()
            let migraineLog = MockMigraineLogStore()
            given(migraineLog)
                .entries(in: .any).willProduce { _ in
                    DeferredTask {
                        try? asked.send()
                        return stored.value
                    }.eraseToAnyUnitOfWork()
                }
                .updateStart(of: .any, to: .any).willProduce { entry, start in
                    DeferredTask {
                        stored.withValue { entries in
                            entries.removeAll { $0.id == entry.id }
                            entries.insert(entry.replacingStart(with: start), at: 0)
                        }
                    }.eraseToAnyUnitOfWork()
                }
            Container.migraineLogStore.register { migraineLog }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).entries(in: .any).willProduce { _ in DeferredTask { [PressureHistoryEntry]() }.eraseToAnyUnitOfWork() }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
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
            let label = "Change when the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM started"
            let moved = Date(timeIntervalSince1970: 1_796_658_120)
            var offsetBefore: CGFloat?
            var offsetAfter: CGFloat?
            let height: CGFloat = 844

            let sut = HistoryView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                    // The scroll lands at once under Reduce Motion, which SwiftUI's
                    // accessibilityReduceMotion can only read; this is the key it reads.
                    .environment(\._accessibilityReduceMotion, true)
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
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
            // The log's own scroll view, the tallest on screen.
            let logOffset: @MainActor @Sendable () -> CGFloat? = {
                var views: [UIView] = [window]
                var found: [UIScrollView] = []
                while let view = views.popLast() {
                    if let scrollView = view as? UIScrollView { found.append(scrollView) }
                    views.append(contentsOf: view.subviews)
                }
                return found.max { $0.contentSize.height < $1.contentSize.height }?.contentOffset.y
            }
            window.layoutIfNeeded()
            offsetBefore = logOffset()
            try await sut.inspection.inspect { view in
                try view.find(viewWithAccessibilityLabel: label).button().tap()
            }
            try await sut.inspection.inspect { view in
                try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker().select(date: moved)
            }
            try await sut.inspection.inspect { view in
                try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityIdentifier: "entryChangeSaved") }) != nil,
                timeout: .seconds(60)
            )
            // The scroll follows the words, in the update after the one that shows them.
            try await wait(
                until: await MainActor.run {
                    window.layoutIfNeeded()
                    return (logOffset() ?? 0) > 0
                },
                timeout: .seconds(60)
            )
            offsetAfter = logOffset()

            #expect(try #require(offsetBefore) <= 0)
            #expect(try #require(offsetAfter) > 0)
        }
    }
}

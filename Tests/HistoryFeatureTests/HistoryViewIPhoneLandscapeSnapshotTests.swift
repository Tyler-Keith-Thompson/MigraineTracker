import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import Clocks
import BazelSnapshotTesting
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

// The history screen on a large iPhone held sideways, a regular width at the default text size, in
// light and dark: the period's control, the chips, the chart, the marks' button, the histograms'
// heading and the log's row each reach the trailing margin, and the moment held, the hour of the
// second migraine, shows its callout over the chart with every reading opened, the screen around it
// laid out as with no moment. See HistoryViewSnapshotTests.swift for the traits each sets and why.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HistoryViewIPhoneLandscapeSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark])
    func historyViewOnALargeIPhoneHeldSidewaysWithAMomentHeld(colorScheme: ColorScheme) async throws {
        try await withTestContainer {
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
            let entries = [1_797_158_520, 1_797_262_920, 1_797_349_320].map { MigraineEntry(start: Date(timeIntervalSince1970: Double($0))) }
            let asked = SingleValueSubject<Void>()
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in
                DeferredTask {
                    try? asked.send()
                    return entries
                }.eraseToAnyUnitOfWork()
            }
            // A week of the weather's hourly sea-level pressure, swinging over about 20 hPa with a
            // day's ripple on it, its temperature and humidity swinging each day against each other,
            // its air quality index between good and moderate, and two hours of the barometer's, a
            // minute apart, lower and steadier.
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let weather = (1 ... 168).map { (hour: Int) -> PressureReading in
                let swing: Double = 9 * sin(Double(hour) / 18)
                let ripple: Double = 2 * sin(Double(hour) / 4)
                return PressureReading(
                    pressure: Measurement(value: 1_013 + swing + ripple, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                    source: .weather,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: 8 + 6 * sin(Double(hour) * .pi / 12), unit: .celsius),
                        relativeHumidity: 65 - 20 * sin(Double(hour) * .pi / 12)
                    ),
                    airQuality: AirQuality(pm25: 10, usAirQualityIndex: 45 + 25 * sin(Double(hour) / 10))
                )
            }
            let barometer = (1 ... 120).map { (minute: Int) -> PressureReading in
                let swing: Double = 1.5 * sin(Double(minute) / 15)
                return PressureReading(
                    pressure: Measurement(value: 1_001 + swing, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(Double(-minute) * 60),
                    source: .barometer
                )
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).entries(in: .any).willProduce { interval in
                DeferredTask {
                    (weather + barometer).filter { interval.contains($0.timestamp) }.map(PressureHistoryEntry.reading)
                }
                .eraseToAnyUnitOfWork()
            }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
            Container.migraineLogStore.register { migraineLog }
            // Not asked yet, so the screen showing writes nothing to Health.
            let healthService = MockHealthService()
            given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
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
            // As tall as what scrolls, so the image holds the chart, the histograms' heading and the log's
            // row; as wide as a 6.7-inch iPhone held sideways, inset as the system insets it there.
            let size = CGSize(width: 932, height: 1_100)

            let sut = HistoryView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.colorScheme, colorScheme)
                    .environment(\.dynamicTypeSize, .large)
                    .environment(\.horizontalSizeClass, .regular)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.horizontalSizeClass = .regular
            window.traitOverrides.verticalSizeClass = .compact
            window.traitOverrides.preferredContentSizeCategory = .large
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
            window.frame = CGRect(origin: .zero, size: size)
            window.rootViewController = controller
            // On the controller, as the device's own insets reach the screen, rather than only the
            // snapshot's: a NavigationStack's content takes its safe area from its controller, so the
            // snapshot's alone left the rows under the Dynamic Island while the back button kept clear.
            controller.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 59, bottom: 21, right: 59)
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(viewWithAccessibilityLabel: "Your log (3)")
                    _ = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                }) != nil,
                timeout: .seconds(60)
            )
            // The hour of the second migraine, 3:42 PM on December 14: a weather reading and its
            // change, no barometer reading, and the migraine, held as a finger lifted there leaves it.
            try await inspection.inspect { view in
                let panel = try #require(try view.findAll(PressureTimelinePanel.self).first { try $0.actualView().timeline.source == .weather })
                try panel.actualView().scrub(.drag(Date(timeIntervalSince1970: 1_797_262_920)))
                try panel.actualView().scrub(.lift)
            }
            try await wait(
                until: (try? await inspection.inspect { view in
                    // By its start alone: ViewInspector reads a child view without the controller's
                    // locale and time zone, which the image is drawn with.
                    _ = try view.find(ViewType.Text.self, where: { try $0.string().hasPrefix("Migraine started at") })
                }) != nil,
                timeout: .seconds(60)
            )
            try await inspection.inspect { view in
                try view.find(viewWithAccessibilityIdentifier: "allReadings").button().tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(viewWithAccessibilityIdentifier: "allReadingsList")
                }) != nil,
                timeout: .seconds(60)
            )

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(
                        safeArea: .zero,
                        size: size,
                        traits: ViewImageConfig.iPhone13ProMax(.landscape).traits
                    ),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.horizontalSizeClass = .regular
                        traits.preferredContentSizeCategory = .large
                        traits.userInterfaceStyle = UIUserInterfaceStyle(colorScheme)
                    }
                ),
                named: "\(colorScheme)"
            )
        }
    }
}

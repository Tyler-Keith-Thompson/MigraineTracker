import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import Clocks
import BazelSnapshotTesting
import DependencyInjection
import DesignSystem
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

// "Your log" on an iPad, in a regular width, light and dark, at the smallest text size and the
// largest accessibility one: a migraine, a headache and joint pain in the knees, each row with its
// Change time and Change kind, then what came before it and Delete. See HistoryViewSnapshotTests.swift
// for the traits each sets and the gates; this sets the horizontal size class too, and the device
// name the app's root sets on an iPad. Each wait polls until SwiftUI has drawn what it looks for,
// bounded by a minute, as a slow CI runner may take that long.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HistoryLogIPadSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func historyLogOnAnIPad(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
            let entries = [
                MigraineEntry(start: Date(timeIntervalSince1970: 1_797_158_520)),
                MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920), kind: .headache),
                MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .jointPain(.knees))
            ]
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
            given(barometerService).isAvailable.willReturn(false)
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
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 3_000 : 834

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
            UIView.setAnimationsEnabled(false)
            defer { UIView.setAnimationsEnabled(true) }
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(viewWithAccessibilityLabel: "Your log (3)")
                    _ = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                }) != nil,
                timeout: .seconds(60)
            )
            try await inspection.inspect { view in
                try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in _ = try view.find(text: "Tuesday, December 15, 2026") }) != nil,
                timeout: .seconds(60)
            )

            let screen = Snapshotting<UIViewController, UIImage>.image(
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
            )
            // The image starts under the navigation bar: UIKit draws its back chevron small with
            // this test run alone and large after the target's other tests have pushed the log,
            // whatever traits this test gives it, so the bar's pixels hang on the order tests run in.
            // The bar is UIKit's alone; the log under it is what this pins.
            let navigationBarHeight: CGFloat = 100
            let underTheNavigationBar = Snapshotting<UIViewController, UIImage>(
                pathExtension: screen.pathExtension,
                diffing: screen.diffing
            ) { controller in
                screen.snapshot(controller).map { image in
                    let format = UIGraphicsImageRendererFormat()
                    format.scale = image.scale
                    let size = CGSize(width: image.size.width, height: image.size.height - navigationBarHeight)
                    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                        image.draw(at: CGPoint(x: 0, y: -navigationBarHeight))
                    }
                }
            }

            assertBazelSnapshot(
                of: controller,
                as: underTheNavigationBar,
                named: "\(colorScheme)-\(dynamicTypeSize)"
            )
        }
    }
}

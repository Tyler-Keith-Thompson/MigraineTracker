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

// The history screen on an iPad, in a regular width, light and dark, at the smallest text size and
// the largest accessibility one: an iPad has no barometer, so its barometer readings are the
// iPhone's, synced. See HistoryViewSnapshotTests.swift for the traits each sets and the gates; this
// sets the horizontal size class too, the device name the app's root sets on an iPad, and the window
// is an iPad's width and as tall as what scrolls.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HistoryViewIPadSnapshotTests {
    // Each line marks the moment, and the callout beside them shows it, the barometer's line named
    // as from the iPhone.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func historyViewOnAnIPadWithAMomentSelected(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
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
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 4_400 : 1_100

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
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string().hasPrefix("Your log (") })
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

    // The week's weather line goes on as the forecast for three days, every line's axis with it, and
    // the callout beside them shows a moment in the forecast.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func historyViewOnAnIPadWithTheForecastAndAMomentInItSelected(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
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
            // minute apart, lower and steadier. The weather's newest reading is the hour in progress,
            // which the fill keeps, so the forecast's dashes go on from the hour after it.
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
            let weather = (0 ... 168).map { (hour: Int) -> PressureReading in
                let swing: Double = 9 * sin(Double(hour) / 18)
                let ripple: Double = 2 * sin(Double(hour) / 4)
                return PressureReading(
                    pressure: Measurement(value: 1_013 + swing + ripple, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                    source: .weather,
                    location: place,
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
            // Four days of the forecast from 3:00 PM, the hour after the line's last, falling about 8 hPa
            // over the three days a week shows, with the same day's ripple.
            let threePM = Date(timeIntervalSince1970: 1_797_346_800)
            let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                let fall: Double = 8 * sin(Double(hour) / 46)
                let ripple: Double = 2 * sin(Double(-hour) / 4)
                return PressureReading(
                    pressure: Measurement(value: 1_014 - fall + ripple, unit: .hectopascals),
                    timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast,
                    location: place
                )
            })
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { forecast }.eraseToAnyUnitOfWork()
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
            let airQualityService = MockAirQualityForecastService()
            given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { [AirQualityReading]() }.eraseToAnyUnitOfWork()
            }
            Container.airQualityForecastService.register { airQualityService }
            Container.weatherForecastService.register { forecastService }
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
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 4_400 : 1_100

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
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string().hasPrefix("Your log (") })
                    _ = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                    let panels = view.findAll(PressureTimelinePanel.self)
                    let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                    guard try panel.actualView().forecast?.segments.isEmpty == false else {
                        throw InspectionError.notSupported("No forecast yet")
                    }
                }) != nil,
                timeout: .seconds(60)
            )
            // 6:00 PM, two hours into the forecast: the forecast's pressure and its change, no
            // barometer reading and no button to add a migraine, held as a finger lifted there leaves it.
            try await inspection.inspect { view in
                let panel = try #require(try view.findAll(PressureTimelinePanel.self).first { try $0.actualView().timeline.source == .weather })
                try panel.actualView().scrub(.drag(Date(timeIntervalSince1970: 1_797_357_600)))
                try panel.actualView().scrub(.lift)
            }
            try await wait(
                until: (try? await inspection.inspect { view in
                    // By its start alone: ViewInspector reads a child view without the controller's
                    // locale and time zone, which the image is drawn with.
                    _ = try view.find(ViewType.Text.self, where: { try $0.string().hasPrefix("Forecast: ") })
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
}

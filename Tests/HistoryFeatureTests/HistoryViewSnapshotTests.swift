import Afluent
import AfluentTesting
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
@testable import HistoryFeature

// Light and dark, at the smallest text size and the largest accessibility one. Each sets the color
// scheme and the text size, or the image takes the simulator's own settings, and the locale, time
// zone and calendar, or the dates take the Mac's. The mocked log opens a gate when the screen reads
// it, which shows the screen is up and listening for inspections, whose notices it would otherwise
// miss; the list and the charts are written after their reads return, so the test then inspects
// until they show, for up to five seconds. The window is as tall as the screen's content at its text
// size, so the image holds all of what scrolls: the charts and the list under them. The migraines
// fall in the charts' week, so each line marks all three, or, once the button hides them, none.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewSnapshotTests {
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func historyViewListingMigraines(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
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
            Container.migraineLogClock.register { clock }
            Container.historyClock.register { AnyClock(TestClock()) }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register { historyStore }
            Container.pressureUnitPreference.register { unitPreference }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let newest = "Tuesday, December 15, 2026"
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 16_000 : 4_200

            let sut = HistoryView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(text: newest)
                    _ = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram")
                }) != nil,
                timeout: .seconds(5)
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

    // Each line marks the moment, and the readout between them shows it.
    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func historyViewWithAMomentSelected(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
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
            Container.migraineLogClock.register { clock }
            Container.historyClock.register { AnyClock(TestClock()) }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register { historyStore }
            Container.pressureUnitPreference.register { unitPreference }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let newest = "Tuesday, December 15, 2026"
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 16_000 : 4_200

            let sut = HistoryView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(text: newest)
                    _ = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram")
                }) != nil,
                timeout: .seconds(5)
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
                timeout: .seconds(5)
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

    // Once, light at the smallest size: hiding the marks changes only the lines and the button's
    // words, which the other sizes and dark mode draw the same way.
    @Test func historyViewWithMigrainesHidden() async throws {
        try await withTestContainer {
            let colorScheme = ColorScheme.light
            let dynamicTypeSize = DynamicTypeSize.xSmall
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
            Container.migraineLogClock.register { clock }
            Container.historyClock.register { AnyClock(TestClock()) }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.register { historyStore }
            Container.pressureUnitPreference.register { unitPreference }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let newest = "Tuesday, December 15, 2026"
            let height: CGFloat = 4_200

            let sut = HistoryView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(text: newest)
                    _ = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram")
                }) != nil,
                timeout: .seconds(5)
            )
            try await inspection.inspect { view in
                try view.find(button: "Hide migraines").tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(button: "Show migraines")
                }) != nil,
                timeout: .seconds(5)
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

    @Test(arguments: [ColorScheme.light, .dark], [DynamicTypeSize.xSmall, .accessibility5])
    func historyViewWithNothingLogged(colorScheme: ColorScheme, dynamicTypeSize: DynamicTypeSize) async throws {
        try await withTestContainer {
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
            let asked = SingleValueSubject<Void>()
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in
                DeferredTask {
                    try? asked.send()
                    return [MigraineEntry]()
                }.eraseToAnyUnitOfWork()
            }
            let unitPreference = MockPressureUnitPreference()
            given(unitPreference).unit.willReturn(.inchesOfMercury)
            Container.migraineLogStore.register { migraineLog }
            // Not asked yet, so the screen showing writes nothing to Health.
            let healthService = MockHealthService()
            given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.healthWriteQueue.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.migraineLogClock.register { clock }
            Container.historyClock.register { AnyClock(TestClock()) }
            Container.weatherForecastService.register { MockWeatherForecastService() }
            let barometerService = MockBarometerService()
            given(barometerService).isAvailable.willReturn(true)
            Container.barometerService.register { barometerService }
            Container.pressureHistoryStore.useProduction()
            Container.pressureUnitPreference.register { unitPreference }
            let temperaturePreference = MockTemperatureUnitPreference()
            given(temperaturePreference).unit.willReturn(.fahrenheit)
            Container.temperatureUnitPreference.register { temperaturePreference }
            let words = "No migraines logged yet. Tap \"I have a migraine\" on Home when one starts."
            let height: CGFloat = dynamicTypeSize.isAccessibilitySize ? 2_600 : 844

            let sut = HistoryView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(rootView: sut.transaction { $0.disablesAnimations = true })
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(text: words)
                    _ = try view.find(text: "No weather data for this period yet.")
                }) != nil,
                timeout: .seconds(5)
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

import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import BazelSnapshotTesting
import Clocks
import ConcurrencyExtras
import DependencyInjection
import DesignSystem
import Foundation
import HealthService
import MigraineLog
import MigraineLogging
import Mockable
import OptionalFeatures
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

// The chart of all the weather, turned on, on an iPhone: a week of the pressure, temperature, humidity
// and air quality as lines over each other, going on as the forecast for three days, with the hour of a migraine
// held in light and dark, at the smallest, the default and the largest accessibility text size; an hour of
// the forecast held; and at the default size, at rest, and a period with no air quality.
// See HistoryViewSnapshotTests.swift for the traits each sets and the gates. Each wait polls until
// SwiftUI has drawn what it looks for, which no hook announces, so it is bounded by a minute: a slow CI
// runner never runs out of it, and a fast Mac waits only as long as the drawing takes. The time limit
// leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HistoryAllWeatherSnapshotTests {
    @Test(arguments: [
        (AllWeatherScene.momentHeld, AllWeatherLook.lightXSmall),
        (.momentHeld, .darkXSmall),
        (.momentHeld, .lightLarge),
        (.momentHeld, .darkLarge),
        (.earlyMomentHeld, .lightLarge),
        (.middleMomentHeld, .lightLarge),
        (.added, .lightLarge),
        (.added, .darkLarge),
        (.added, .lightAccessibility5),
        (.momentHeld, .lightAccessibility5),
        (.momentHeld, .darkAccessibility5),
        (.atRest, .lightLarge),
        (.forecastMomentHeld, .lightLarge),
        (.forecastMomentHeld, .darkLarge),
        (.forecastMomentHeld, .lightAccessibility5),
        (.noAir, .lightLarge)
    ])
    func allTheWeatherOnAnIPhone(scene: AllWeatherScene, look: AllWeatherLook) async throws {
        try await withTestContainer {
            // Tuesday, December 15, 2026, 3:52 PM UTC.
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            // Two migraines and a headache, or at rest three migraines.
            let entries = LockIsolated([
                MigraineEntry(start: Date(timeIntervalSince1970: 1_796_920_920)),
                MigraineEntry(start: Date(timeIntervalSince1970: 1_797_100_920), kind: scene == .atRest ? .migraine : .headache),
                MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
            ])
            let asked = SingleValueSubject<Void>()
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in
                DeferredTask {
                    try? asked.send()
                    return entries.value
                }.eraseToAnyUnitOfWork()
            }
            given(migraineLog).append(.any).willProduce { entry in
                DeferredTask { entries.withValue { $0.append(entry) } }.eraseToAnyUnitOfWork()
            }
            // The weather by the hour from now, on a front's swing of the pressure with the day's two
            // tides on it, the temperature's and the humidity's days against each other, and the air
            // worse as the wind drops; the same curves for the week past and the days ahead.
            func pressure(_ hour: Int) -> Measurement<UnitPressure> {
                let front: Double = 8 * cos(Double(hour) / 14)
                let tide: Double = 1.1 * cos(Double(hour) * .pi / 6)
                return Measurement(value: 1_012 + front + tide, unit: .hectopascals)
            }
            func conditions(_ hour: Int) -> WeatherConditions {
                let day: Double = cos(Double(hour) * .pi / 12)
                let front: Double = sin(Double(hour) / 14)
                return WeatherConditions(
                    temperature: Measurement(value: 8 + 5 * day - 4 * front, unit: .celsius),
                    relativeHumidity: 62 - 16 * day + 10 * front
                )
            }
            func air(_ hour: Int) -> AirQuality {
                AirQuality(pm25: 10, usAirQualityIndex: 52 + 24 * sin(Double(hour) / 19) + 6 * cos(Double(hour) * .pi / 12))
            }
            let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
            let hasAir = scene != .noAir
            let weather = (-168 ... 0).map { (hour: Int) -> PressureReading in
                PressureReading(
                    pressure: pressure(hour),
                    timestamp: now.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    location: place,
                    conditions: conditions(hour),
                    airQuality: hasAir ? air(hour) : nil
                )
            }
            // Four days of each forecast from 3:00 PM, the hour holding now, of which the week shows
            // three from the hour after.
            let threePM = Date(timeIntervalSince1970: 1_797_346_800)
            let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                PressureReading(
                    pressure: pressure(hour),
                    timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast,
                    location: place,
                    conditions: conditions(hour)
                )
            })
            let airForecast = !hasAir ? [] : (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                AirQualityReading(timestamp: threePM.addingTimeInterval(Double(hour) * 3_600), airQuality: air(hour))
            }
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { forecast }.eraseToAnyUnitOfWork()
            }
            let airQualityService = MockAirQualityForecastService()
            given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask { airForecast }.eraseToAnyUnitOfWork()
            }
            let historyStore = MockPressureHistoryStore()
            given(historyStore).entries(in: .any).willProduce { interval in
                DeferredTask {
                    weather.filter { interval.contains($0.timestamp) }.map(PressureHistoryEntry.reading)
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
            given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { HealthSamples() }.eraseToAnyUnitOfWork() }
            Container.healthService.register { healthService }
            Container.healthWriteQueue.useProduction()
            Container.unkeptMigraines.useProduction()
            Container.pendingHealthRemovals.useProduction()
            Container.lostMigraines.useProduction()
            Container.migraineLogClock.register { clock }
            Container.historyClock.register { AnyClock(TestClock()) }
            Container.airQualityForecastService.register { airQualityService }
            Container.weatherForecastService.register { forecastService }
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
            let height: CGFloat = look.dynamicTypeSize.isAccessibilitySize ? 3_800 : 1_000

            let sut = HistoryView(optionalFeatures: [.allWeatherChart])
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.colorScheme, look.colorScheme)
                    .environment(\.dynamicTypeSize, look.dynamicTypeSize)
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                    .transaction { $0.disablesAnimations = true }
            )
            // tools/test_host runs every simulator test inside an app, so a scene is connected.
            let windowScene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: windowScene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(look.dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(look.colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            // The air's forecast is drawn last; without it, the humidity's comes with the weather's.
            let last = hasAir ? "airQualityKey" : "humidityKey"
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string().hasPrefix("Your log (") })
                    guard try view.find(viewWithAccessibilityIdentifier: last).accessibilityValue().string().contains("orecast") else {
                        throw InspectionError.notSupported("No forecast yet")
                    }
                }) != nil,
                timeout: .seconds(60)
            )
            // The hour of the last migraine, 6:00 PM, two hours into the forecast, 6:00 AM on the first whole
            // day, or 3:00 PM on December 13, the plot's middle, held as a finger lifted there leaves it.
            let moment: Double? = switch scene {
            case .atRest: nil
            case .momentHeld, .noAir: 1_797_262_920
            case .forecastMomentHeld: 1_797_357_600
            case .earlyMomentHeld: 1_796_796_000
            case .middleMomentHeld, .added: 1_797_174_000
            }
            if let moment {
                try await inspection.inspect { view in
                    let panel = try view.find(AllWeatherPanel.self).actualView()
                    panel.scrub(.drag(Date(timeIntervalSince1970: moment)))
                    panel.scrub(.lift)
                }
                try await wait(
                    until: (try? await inspection.inspect { view in
                        _ = try view.find(MomentCallout.self)
                    }) != nil,
                    timeout: .seconds(60)
                )
            }
            if scene == .added {
                try await inspection.inspect { view in
                    try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                }
                try await wait(
                    until: (try? await inspection.inspect { view in
                        _ = try view.find(viewWithAccessibilityIdentifier: "changeAddedMigraineTime")
                        guard try view.find(AllWeatherPanel.self).actualView().marks.marked.count == 4 else {
                            throw InspectionError.notSupported("Not marked yet")
                        }
                    }) != nil,
                    timeout: .seconds(60)
                )
            }

            assertBazelSnapshot(
                of: controller,
                as: .image(
                    on: ViewImageConfig(safeArea: ViewImageConfig.iPhone13.safeArea, size: CGSize(width: 390, height: height), traits: .init()),
                    perceptualPrecision: 0.98,
                    traits: UITraitCollection { traits in
                        traits.preferredContentSizeCategory = UIContentSizeCategory(look.dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(look.colorScheme)
                    }
                ),
                named: "\(scene)-\(look)",
                redrawsSymbols: true
            )
        }
    }
}

/// What the chart of all the weather shows in an image.
enum AllWeatherScene: String, Sendable, CustomStringConvertible {
    /// The week and its forecast, three migraines marked, no moment selected.
    case atRest
    /// The hour of a migraine held, a headache among the marks.
    case momentHeld
    /// An hour of the forecast held.
    case forecastMomentHeld
    /// An hour at the plot's leading edge held, in which nothing started.
    case earlyMomentHeld
    /// The hour in the middle of the plot held, where the callout has the least room beside the rule.
    case middleMomentHeld
    /// A migraine just added at the hour in the middle of the plot.
    case added
    /// The hour of a migraine held, over a period with no air quality.
    case noAir

    var description: String { rawValue }
}

/// A color scheme and text size an image is drawn in.
enum AllWeatherLook: String, CaseIterable, Sendable, CustomStringConvertible {
    case lightXSmall = "light-xSmall"
    case darkXSmall = "dark-xSmall"
    case lightLarge = "light-large"
    case darkLarge = "dark-large"
    case lightXXXLarge = "light-xxxLarge"
    case lightAccessibility5 = "light-accessibility5"
    case darkAccessibility5 = "dark-accessibility5"

    var description: String { rawValue }

    var colorScheme: ColorScheme {
        switch self {
        case .lightXSmall, .lightLarge, .lightXXXLarge, .lightAccessibility5: .light
        case .darkXSmall, .darkLarge, .darkAccessibility5: .dark
        }
    }

    var dynamicTypeSize: DynamicTypeSize {
        switch self {
        case .lightXSmall, .darkXSmall: .xSmall
        case .lightLarge, .darkLarge: .large
        case .lightXXXLarge: .xxxLarge
        case .lightAccessibility5, .darkAccessibility5: .accessibility5
        }
    }
}

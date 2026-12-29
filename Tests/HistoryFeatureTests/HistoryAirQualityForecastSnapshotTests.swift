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
import PressureTimelineModule
import PressureUnits
import SnapshotTesting
import SwiftUI
import Testing
import UIKit
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// The air quality chart when one forecast stands without the other, a moment held, in light and dark, at
// the smallest text size and the largest accessibility one, on an iPhone and, in a regular width, an
// iPad: with no air in the week's history, the forecast's dashes alone over the shaded span; with
// the weather's forecast failed, the air's dashes still after the history; with the air's failed,
// the chart ending at now, with no shade and no stretch past it. See HistoryViewSnapshotTests.swift
// for the traits each sets and the gates.
// Each wait polls until SwiftUI has drawn what it looks for, which no hook announces, so it is bounded
// by a minute: a slow CI runner never runs out of it, and a fast Mac waits only as long as the
// drawing takes. The time limit leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HistoryAirQualityForecastSnapshotTests {
    // The air quality chart in each of the three, with a moment held: in the forecast where there is
    // one, in the history where there isn't.
    @Test(arguments: AirQualityForecastCase.allCases, SnapshotLook.allCases)
    func airQualityChartWhenOneForecastStandsAlone(state: AirQualityForecastCase, look: SnapshotLook) async throws {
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
            // A week of the weather's hourly sea-level pressure, temperature and humidity, its air
            // quality index between good and moderate unless the history holds no air.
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
                    airQuality: state == .noAirHistory ? nil : AirQuality(pm25: 10, usAirQualityIndex: 45 + 25 * sin(Double(hour) / 10))
                )
            }
            // Four days of the forecast from 3:00 PM, its temperature and humidity going on with their
            // daily swing.
            let threePM = Date(timeIntervalSince1970: 1_797_346_800)
            let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                let fall: Double = 8 * sin(Double(hour) / 46)
                let ripple: Double = 2 * sin(Double(-hour) / 4)
                return PressureReading(
                    pressure: Measurement(value: 1_014 - fall + ripple, unit: .hectopascals),
                    timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast,
                    location: place,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: 8 + 6 * sin(Double(-hour) * .pi / 12), unit: .celsius),
                        relativeHumidity: 65 - 20 * sin(Double(-hour) * .pi / 12)
                    )
                )
            })
            // The air quality forecast's index for the same hours, going on from the history's swing.
            let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                AirQualityReading(
                    timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                    airQuality: AirQuality(pm25: 10, usAirQualityIndex: 45 + 25 * sin(Double(-hour) / 10))
                )
            }
            let weatherAnswered = SingleValueSubject<Void>()
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask<WeatherForecast> {
                    try? weatherAnswered.send()
                    if state == .weatherForecastFailed {
                        throw WeatherHistoryError.unavailable
                    }
                    return forecast
                }
                .eraseToAnyUnitOfWork()
            }
            let airQualityService = MockAirQualityForecastService()
            given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask<[AirQualityReading]> {
                    if state == .airForecastFailed {
                        throw AirQualityHistoryError.unavailable
                    }
                    return air
                }
                .eraseToAnyUnitOfWork()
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
            let height: CGFloat = look.dynamicTypeSize.isAccessibilitySize ? 4_400 : 1_400

            let sut = HistoryView()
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
            let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
            let window = UIWindow(windowScene: scene)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(look.dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(look.colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            // Air from the first look, as switching charts just before the image left the page drawn
            // a few points off. The weather's forecast doesn't change the air quality chart when the
            // air's failed, so it is enough that it answered; otherwise the gate waits for the air's
            // dashes.
            try await weatherAnswered.execute()
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string().hasPrefix("Your log (") })
                    try view.find(button: "Air").tap()
                    let panel = try view.find(ConditionTimelinePanel.self).actualView()
                    guard panel.timeline.condition == .usAirQualityIndex,
                          state == .airForecastFailed || panel.forecast?.segments.isEmpty == false else {
                        throw InspectionError.notSupported("No forecast yet")
                    }
                }) != nil,
                timeout: .seconds(60)
            )
            // A moment held, as a finger lifted there leaves it: 6:00 PM, two hours into the forecast,
            // where there is one; 1:00 PM, in the history, where there isn't.
            let held = state == .airForecastFailed ? 1_797_339_600 : 1_797_357_600
            try await inspection.inspect { view in
                let panel = try view.find(ConditionTimelinePanel.self).actualView()
                panel.scrub(.drag(Date(timeIntervalSince1970: Double(held))))
                panel.scrub(.lift)
            }
            try await wait(
                until: (try? await inspection.inspect { view in
                    // By its value alone: ViewInspector reads a child view without the controller's
                    // locale and time zone, which the image is drawn with.
                    _ = try view.find(MomentCallout.self).find(ViewType.Text.self, where: { text in
                        let value = try text.string()
                        return state == .airForecastFailed
                            ? value.hasSuffix(", Good") || value.hasSuffix(", Moderate")
                            : value.hasPrefix("Forecast: ")
                    })
                }) != nil,
                timeout: .seconds(60)
            )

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
                named: "\(state)-\(look)"
            )
        }
    }

    // The same three on an iPad, in a regular width, where the chart spans the width between the
    // margins.
    @Test(arguments: AirQualityForecastCase.allCases, [SnapshotLook.lightXSmall, .darkAccessibility5])
    func airQualityChartOnAnIPadWhenOneForecastStandsAlone(state: AirQualityForecastCase, look: SnapshotLook) async throws {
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
            // A week of the weather's hourly sea-level pressure, temperature and humidity, its air
            // quality index between good and moderate unless the history holds no air.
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
                    airQuality: state == .noAirHistory ? nil : AirQuality(pm25: 10, usAirQualityIndex: 45 + 25 * sin(Double(hour) / 10))
                )
            }
            // Four days of the forecast from 3:00 PM, its temperature and humidity going on with their
            // daily swing.
            let threePM = Date(timeIntervalSince1970: 1_797_346_800)
            let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                let fall: Double = 8 * sin(Double(hour) / 46)
                let ripple: Double = 2 * sin(Double(-hour) / 4)
                return PressureReading(
                    pressure: Measurement(value: 1_014 - fall + ripple, unit: .hectopascals),
                    timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                    source: .forecast,
                    location: place,
                    conditions: WeatherConditions(
                        temperature: Measurement(value: 8 + 6 * sin(Double(-hour) * .pi / 12), unit: .celsius),
                        relativeHumidity: 65 - 20 * sin(Double(-hour) * .pi / 12)
                    )
                )
            })
            // The air quality forecast's index for the same hours, going on from the history's swing.
            let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                AirQualityReading(
                    timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                    airQuality: AirQuality(pm25: 10, usAirQualityIndex: 45 + 25 * sin(Double(-hour) / 10))
                )
            }
            let weatherAnswered = SingleValueSubject<Void>()
            let forecastService = MockWeatherForecastService()
            given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask<WeatherForecast> {
                    try? weatherAnswered.send()
                    if state == .weatherForecastFailed {
                        throw WeatherHistoryError.unavailable
                    }
                    return forecast
                }
                .eraseToAnyUnitOfWork()
            }
            let airQualityService = MockAirQualityForecastService()
            given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                DeferredTask<[AirQualityReading]> {
                    if state == .airForecastFailed {
                        throw AirQualityHistoryError.unavailable
                    }
                    return air
                }
                .eraseToAnyUnitOfWork()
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
            let height: CGFloat = look.dynamicTypeSize.isAccessibilitySize ? 4_400 : 1_100

            let sut = HistoryView()
            // The poll below runs off the main actor, so it holds the inspection rather than the view.
            let inspection = sut.inspection
            let controller = UIHostingController(
                rootView: sut
                    .environment(\.colorScheme, look.colorScheme)
                    .environment(\.dynamicTypeSize, look.dynamicTypeSize)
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
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(look.dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(look.colorScheme)
            window.frame = CGRect(x: 0, y: 0, width: 1_194, height: height)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            // Air from the first look, as switching charts just before the image left the page drawn
            // a few points off. The weather's forecast doesn't change the air quality chart when the
            // air's failed, so it is enough that it answered; otherwise the gate waits for the air's
            // dashes.
            try await weatherAnswered.execute()
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string().hasPrefix("Your log (") })
                    try view.find(button: "Air").tap()
                    let panel = try view.find(ConditionTimelinePanel.self).actualView()
                    guard panel.timeline.condition == .usAirQualityIndex,
                          state == .airForecastFailed || panel.forecast?.segments.isEmpty == false else {
                        throw InspectionError.notSupported("No forecast yet")
                    }
                }) != nil,
                timeout: .seconds(60)
            )
            // A moment held, as a finger lifted there leaves it: 6:00 PM, two hours into the forecast,
            // where there is one; 1:00 PM, in the history, where there isn't.
            let held = state == .airForecastFailed ? 1_797_339_600 : 1_797_357_600
            try await inspection.inspect { view in
                let panel = try view.find(ConditionTimelinePanel.self).actualView()
                panel.scrub(.drag(Date(timeIntervalSince1970: Double(held))))
                panel.scrub(.lift)
            }
            try await wait(
                until: (try? await inspection.inspect { view in
                    // By its value alone: ViewInspector reads a child view without the controller's
                    // locale and time zone, which the image is drawn with.
                    _ = try view.find(MomentCallout.self).find(ViewType.Text.self, where: { text in
                        let value = try text.string()
                        return state == .airForecastFailed
                            ? value.hasSuffix(", Good") || value.hasSuffix(", Moderate")
                            : value.hasPrefix("Forecast: ")
                    })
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
                        traits.preferredContentSizeCategory = UIContentSizeCategory(look.dynamicTypeSize)
                        traits.userInterfaceStyle = UIUserInterfaceStyle(look.colorScheme)
                    }
                ),
                named: "\(state)-\(look)"
            )
        }
    }
}

/// Which of the air quality chart's forecast cases an image draws.
enum AirQualityForecastCase: String, CaseIterable, Sendable, CustomStringConvertible {
    /// The week's history holds no air; both forecasts answer.
    case noAirHistory
    /// The weather's forecast can't be read; the air's answers.
    case weatherForecastFailed
    /// The air's forecast can't be read; the weather's answers.
    case airForecastFailed

    var description: String { rawValue }
}

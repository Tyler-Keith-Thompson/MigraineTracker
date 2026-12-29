import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
import BazelSnapshotTesting
import Clocks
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

// The barometer's line on the chart of all the weather, on an iPhone, where it moved apart from the
// weather's: a week in which it went down for ten hours on December 13, at rest, with an hour of it held,
// and with each of the two pressures brought forward; the same dive gone off the scale; and a month with
// two days of it, drawn by the day.
// See HistoryViewSnapshotTests.swift for the traits each sets and the gates. Each wait polls until
// SwiftUI has drawn what it looks for, which no hook announces, so it is bounded by a minute: a slow CI
// runner never runs out of it, and a fast Mac waits only as long as the drawing takes. The time limit
// leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HistoryAllWeatherBarometerSnapshotTests {
    @Test(arguments: [
        (AllWeatherBarometerScene.weekHeld, AllWeatherLook.lightXSmall),
        (.weekHeld, .lightLarge),
        (.weekHeld, .darkLarge),
        (.weekHeld, .lightAccessibility5),
        (.weekHeld, .darkAccessibility5),
        (.weekAtRest, .lightLarge),
        (.weekAtRest, .darkLarge),
        (.weekForward, .lightLarge),
        (.weekPressureForward, .lightLarge),
        (.weekOffTheScale, .lightLarge),
        (.monthAtRest, .lightLarge)
    ])
    func theBarometerOnAnIPhone(scene: AllWeatherBarometerScene, look: AllWeatherLook) async throws {
        try await withTestContainer {
            // Tuesday, December 15, 2026, 3:52 PM UTC.
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let clock = MockWallClock()
            given(clock).now.willReturn(now)
            // Two migraines and a headache.
            let entries = [
                MigraineEntry(start: Date(timeIntervalSince1970: 1_796_920_920)),
                MigraineEntry(start: Date(timeIntervalSince1970: 1_797_100_920), kind: .headache),
                MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
            ]
            let asked = SingleValueSubject<Void>()
            let migraineLog = MockMigraineLogStore()
            given(migraineLog).entries(in: .any).willProduce { _ in
                DeferredTask {
                    try? asked.send()
                    return entries
                }.eraseToAnyUnitOfWork()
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
            let place = BarometerService::Coordinate(latitude: 40.71, longitude: -74.01)
            let weather = (-scene.hours ... 0).map { (hour: Int) -> PressureReading in
                PressureReading(
                    pressure: pressure(hour),
                    timestamp: now.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    location: place,
                    conditions: conditions(hour),
                    airQuality: air(hour)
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
            let airForecast = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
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
            // The phone's barometer 12 hPa under the weather, read each hour from 7:00 AM to 11:00 PM: a
            // half of a hectopascal of noise, and what the scene has it depart by.
            let barometer = (-scene.hours ... 0).compactMap { (hour: Int) -> PressureReading? in
                let hourOfDay = (hour + scene.hours + 15) % 24
                guard hourOfDay >= 7 else { return nil }
                let noise: Double = hour.isMultiple(of: 2) ? 0.25 : -0.25
                let weather = (pressure(hour).value + pressure(hour + 1).value) / 2
                return PressureReading(
                    pressure: Measurement(value: weather - 12 + noise + scene.departure(hour), unit: .hectopascals),
                    timestamp: now.addingTimeInterval(Double(hour) * 3_600 - 1_200),
                    source: .barometer,
                    location: place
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
            // Each day's night, from about 11:00 PM to about 6:30 AM with a break in it, and hourly heart
            // rate variability through it, and an afternoon nap. Nothing four days ago.
            let midnight = Date(timeIntervalSince1970: 1_797_292_800)
            func hour(_ hour: Double, day: Int) -> Date {
                midnight.addingTimeInterval((Double(day) * 24 + hour) * 3_600)
            }
            let days = (-(scene.hours / 24 + 2) ... 0).filter { $0 != -4 }
            let sleep = days.flatMap { (day: Int) -> [HealthSample] in
                let swing: Double = sin(Double(day) * 1.7)
                return [
                    HealthSample(start: hour(-1 + swing, day: day), end: hour(2.5, day: day), value: 1),
                    HealthSample(start: hour(2.75, day: day), end: hour(6.6 - swing / 2, day: day), value: 1),
                    HealthSample(start: hour(13, day: day), end: hour(13.5, day: day), value: 1)
                ]
            }
            let heart = days.flatMap { (day: Int) -> [HealthSample] in
                (0 ..< 6).map { (index: Int) -> HealthSample in
                    let value: Double = 48 + 9 * sin(Double(day) * 1.1) + Double(index)
                    return HealthSample(start: hour(Double(index), day: day), end: hour(Double(index + 1), day: day), value: value)
                }
            }
            let samples = HealthSamples([.sleep: sleep, .heartRateVariability: heart])
            given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { samples }.eraseToAnyUnitOfWork() }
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
            let height: CGFloat = look.dynamicTypeSize.isAccessibilitySize ? 4_800 : 1_200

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
            window.frame = CGRect(x: 0, y: 0, width: 390, height: height)
            window.traitOverrides.preferredContentSizeCategory = UIContentSizeCategory(look.dynamicTypeSize)
            window.traitOverrides.userInterfaceStyle = UIUserInterfaceStyle(look.colorScheme)
            window.rootViewController = controller
            window.isHidden = false
            defer { window.isHidden = true }
            try await asked.execute()
            if scene.period != .week {
                try await wait(
                    until: (try? await inspection.inspect { view in
                        try view.find(ViewType.Picker.self).select(value: scene.period)
                    }) != nil,
                    timeout: .seconds(60)
                )
            }
            // The key of the period picked, and over the week the air's forecast, which is drawn last.
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string().hasPrefix("Your log (") })
                    let panel = try view.find(AllWeatherPanel.self)
                    guard try panel.actualView().charts.period == scene.period else { throw InspectionError.notSupported("Another period") }
                    _ = try panel.find(viewWithAccessibilityIdentifier: "barometerKey")
                    _ = try panel.find(viewWithAccessibilityIdentifier: "heartRateVariabilityKey")
                    let air = try panel.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                    guard scene.period != .week || air.contains("orecast") else { throw InspectionError.notSupported("No forecast yet") }
                }) != nil,
                timeout: .seconds(60)
            )
            // Held as a finger lifted there leaves it.
            if let moment = scene.moment {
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
            if let forward = scene.forward {
                try await inspection.inspect { view in
                    try view.find(viewWithAccessibilityIdentifier: forward.identifier).button().tap()
                }
                try await wait(
                    until: (try? await inspection.inspect { view in
                        guard try view.find(OverlaidChart.self).actualView().forward == [forward] else {
                            throw InspectionError.notSupported("Not forward yet")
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

/// What the chart of all the weather shows in an image with the barometer's line.
enum AllWeatherBarometerScene: String, Sendable, CustomStringConvertible {
    /// The week and its forecast, no moment selected.
    case weekAtRest
    /// An hour of the barometer's departure held.
    case weekHeld
    /// The week at rest with the barometer brought forward.
    case weekForward
    /// The week at rest with the pressure brought forward.
    case weekPressureForward
    /// The week at rest with a departure too large for the scale.
    case weekOffTheScale
    /// The month, no moment selected.
    case monthAtRest

    var description: String { rawValue }

    var period: HistoryPeriod {
        self == .monthAtRest ? .month : .week
    }

    /// How far back the readings go.
    var hours: Int {
        self == .monthAtRest ? 31 * 24 : 7 * 24
    }

    /// The series brought forward, as a tap on its entry in the key does.
    var forward: OverlaidSeries? {
        switch self {
        case .weekForward: .barometer
        case .weekPressureForward: .weather(.pressure)
        case .weekAtRest, .weekHeld, .weekOffTheScale, .monthAtRest: nil
        }
    }

    /// The moment held, 3:00 PM on December 13, in seconds since 1970, or nil at rest.
    var moment: Double? {
        self == .weekHeld ? 1_797_174_000 : nil
    }

    /// How far the barometer departs from the weather `hour` hours from 3:52 PM on December 15, in
    /// hectopascals: down and back from 10:00 AM to 8:00 PM on December 13, or for all of December 3 and 4.
    func departure(_ hour: Int) -> Double {
        guard self != .monthAtRest else { return (-303 ... -256).contains(hour) ? -8 : 0 }
        let share = Double(hour + 53) / 10
        guard (0 ... 1).contains(share) else { return 0 }
        return (self == .weekOffTheScale ? -60 : -9) * sin(share * .pi)
    }
}

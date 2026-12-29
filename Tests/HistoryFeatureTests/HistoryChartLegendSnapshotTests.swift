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

// How to read a chart, open: all the weather with the pressure broken on December 11 and the barometer beside
// it, and with neither sleep nor heart rate variability; the barometer's chart, broken each night; and the
// pressure's, with the same break and its forecast.
// See HistoryViewSnapshotTests.swift for the traits each sets and the gates. Each wait polls until
// SwiftUI has drawn what it looks for, which no hook announces, so it is bounded by a minute: a slow CI
// runner never runs out of it, and a fast Mac waits only as long as the drawing takes. The time limit
// leaves room for the several waits a test makes.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(3)))
struct HistoryChartLegendSnapshotTests {
    @Test(arguments: ["All weather", "Barometer", "Pressure"], [AllWeatherLook.lightXSmall, .lightLarge, .darkLarge, .lightAccessibility5])
    func theLegendOpenOnAnIPhone(chip: String, look: AllWeatherLook) async throws {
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
            func pressure(_ hour: Double) -> Measurement<UnitPressure> {
                let front: Double = 8 * cos(hour / 14)
                let tide: Double = 1.1 * cos(hour * .pi / 6)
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
            let weather = (-168 ... 0).filter { !(-108 ... -96).contains($0) }.map { (hour: Int) -> PressureReading in
                PressureReading(
                    pressure: pressure(Double(hour)),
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
                    pressure: pressure(Double(hour)),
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
            // The phone's barometer 12 hPa under the weather, read each half hour from 7:00 AM to 11:00 PM: a
            // half of a hectopascal of noise, and down and back from 10:00 AM to 8:00 PM on December 13.
            let barometer = (-336 ... 0).compactMap { (half: Int) -> PressureReading? in
                let hour = Double(half) / 2
                let hourOfDay = (half + 336 + 30) % 48
                guard hourOfDay >= 14 else { return nil }
                let noise: Double = half.isMultiple(of: 2) ? 0.25 : -0.25
                let share = (hour + 53) / 10
                let departure: Double = (0 ... 1).contains(share) ? -9 * sin(share * .pi) : 0
                return PressureReading(
                    pressure: Measurement(value: pressure(hour).value - 12 + noise + departure, unit: .hectopascals),
                    timestamp: now.addingTimeInterval(hour * 3_600 - 1_200),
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
                    // None at all, or the image can take the legend and what it pushes down on their way.
                    .transaction { transaction in
                        transaction.animation = nil
                        transaction.disablesAnimations = true
                    }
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
            // The air's forecast is drawn last.
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string().hasPrefix("Your log (") })
                    let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                    guard air.contains("orecast") else { throw InspectionError.notSupported("No forecast yet") }
                }) != nil,
                timeout: .seconds(60)
            )
            try await inspection.inspect { view in
                try view.find(viewWithAccessibilityIdentifier: "chartLegendButton").button().tap()
            }
            try await inspection.inspect { view in
                try view.find(button: chip).tap()
            }
            try await wait(
                until: (try? await inspection.inspect { view in
                    _ = try view.find(ChartLegend.self)
                    guard (try? view.find(AllWeatherPanel.self)) != nil || chip != "All weather",
                          (try? view.find(PressureTimelinePanel.self)) != nil || chip == "All weather"
                    else { throw InspectionError.notSupported("Another chart") }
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
                named: "\(chip.replacing(" ", with: ""))-\(look)",
                redrawsSymbols: true
            )
        }
    }
}

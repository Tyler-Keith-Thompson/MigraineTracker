import Afluent
import AfluentTesting
import AirQualityHistory
import Announcements
import BarometerService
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
import SwiftUI
import Testing
import UIKit
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// How to read the sleep and heart rate variability on the chart of all the weather, which a button shows and
// hides. The clock, the place, the weather and the forecast are HistoryViewAllWeatherHealthTests'.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewHealthLegendTests {
    // Closed to start with, so only the button is new; open, it says what each mark the plot draws is, in
    // words VoiceOver reads, and nothing of a kind it doesn't draw. A second tap closes it.
    @Test(arguments: HealthLegendScene.allCases.filter { !$0.quantities.isEmpty })
    func theButtonShowsWhatTheMarksDrawnMean(scene: HealthLegendScene) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = ([0, 1, 2, 3, 4, 5, 6] + scene.earlierHours).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour % 7), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour % 7), unit: .fahrenheit), relativeHumidity: 50 + Double(hour % 7)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour % 7))
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit),
                            relativeHumidity: 67 + Double(hour % 4)
                        )
                    )
                })
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                // Each day's night, 11:00 PM to 6:12 AM, and its heart rate variability of 48 ms.
                let midnight = Date(timeIntervalSince1970: 1_797_292_800)
                let days = (0 ..< scene.recordedDays).map { midnight.addingTimeInterval(Double(-$0) * 86_400) }
                let sleep = days.map { HealthSample(start: $0.addingTimeInterval(-3_600), end: $0.addingTimeInterval(22_320), value: 1) }
                let heart = days.map { HealthSample(start: $0, end: $0.addingTimeInterval(3_600), value: 48) }
                let samples = HealthSamples([
                    .sleep: scene.quantities.contains(.sleep) ? sleep : [],
                    .heartRateVariability: scene.quantities.contains(.heartRateVariability) ? heart : []
                ])
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { samples }.eraseToAnyUnitOfWork() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                Container.barometerService.register { barometerService }
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                var actualClosed: [String] = []
                var actualLines: [String] = []
                var actualHidden: [Bool] = []
                var actualOpen: [String] = []
                var actualClosedAgain: Bool?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The polls below run off the main actor, so they hold the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            guard air.contains("Then the forecast"),
                                  try view.find(OverlaidChart.self).actualView().plot.health.map(\.quantity) == scene.quantities
                            else { throw InspectionError.notSupported("Not drawn yet") }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: scene.period)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try view.find(AllWeatherPanel.self).actualView().charts.period == scene.period,
                                  try view.find(OverlaidChart.self).actualView().plot.health.map(\.quantity) == scene.quantities
                            else { throw InspectionError.notSupported("Another period") }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await inspection.inspect { view in
                        let button = try view.find(viewWithAccessibilityIdentifier: "healthLegendButton")
                        actualClosed = [
                            try button.accessibilityLabel().string(), try button.accessibilityValue().string(),
                            try button.accessibilityHint().string()
                        ]
                        #expect(throws: InspectionError.self) { try view.find(HealthLegend.self) }
                        try button.button().tap()
                    }
                    try await inspection.inspect { view in
                        let notes = try view.find(HealthLegend.self).findAll(InlineNote.self)
                        actualLines = try notes.map { try $0.find(ViewType.Text.self).string() }
                        actualHidden = notes.map { note in
                            // Whether it or anything around it keeps VoiceOver out.
                            (try? note.find(ViewType.ClassifiedView.self, relation: .parent) { (try? $0.accessibilityHidden()) == true }) != nil
                        }
                        let button = try view.find(viewWithAccessibilityIdentifier: "healthLegendButton")
                        actualOpen = [try button.accessibilityValue().string(), try button.accessibilityHint().string()]
                        try button.button().tap()
                    }
                    try await inspection.inspect { view in
                        actualClosedAgain = (try? view.find(HealthLegend.self)) == nil
                    }
                }

                #expect(actualClosed == [scene.expectedLabel, "Hidden", "Shows what the marks mean."])
                #expect(actualLines == scene.expectedLines)
                #expect(actualHidden.allSatisfy { !$0 })
                #expect(actualOpen == ["Shown", "Hides what the marks mean."])
                #expect(actualClosedAgain == true)
            }
        }
    }

    // Open over the week, then over the whole history, whose marks are a week's: the words follow, still open.
    @Test func theWordsFollowThePeriodWhileOpen() async throws {
        let scene = HealthLegendScene.byTheWeek
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = ([0, 1, 2, 3, 4, 5, 6] + scene.earlierHours).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour % 7), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour % 7), unit: .fahrenheit), relativeHumidity: 50 + Double(hour % 7)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour % 7))
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit),
                            relativeHumidity: 67 + Double(hour % 4)
                        )
                    )
                })
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                // Each day's night, 11:00 PM to 6:12 AM, and its heart rate variability of 48 ms.
                let midnight = Date(timeIntervalSince1970: 1_797_292_800)
                let days = (0 ..< scene.recordedDays).map { midnight.addingTimeInterval(Double(-$0) * 86_400) }
                let sleep = days.map { HealthSample(start: $0.addingTimeInterval(-3_600), end: $0.addingTimeInterval(22_320), value: 1) }
                let heart = days.map { HealthSample(start: $0, end: $0.addingTimeInterval(3_600), value: 48) }
                let samples = HealthSamples([
                    .sleep: scene.quantities.contains(.sleep) ? sleep : [],
                    .heartRateVariability: scene.quantities.contains(.heartRateVariability) ? heart : []
                ])
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { samples }.eraseToAnyUnitOfWork() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                Container.barometerService.register { barometerService }
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                var actual: [[String]] = []

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The polls below run off the main actor, so they hold the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            guard air.contains("Then the forecast"),
                                  try view.find(OverlaidChart.self).actualView().plot.health.map(\.quantity) == scene.quantities
                            else { throw InspectionError.notSupported("Not drawn yet") }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "healthLegendButton").button().tap()
                    }
                    try await inspection.inspect { view in
                        let notes = try view.find(HealthLegend.self).findAll(InlineNote.self)
                        actual.append(try notes.map { try $0.find(ViewType.Text.self).string() })
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.all)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try view.find(AllWeatherPanel.self).actualView().charts.period == .all else {
                                throw InspectionError.notSupported("Another period")
                            }
                            _ = try view.find(HealthLegend.self)
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await inspection.inspect { view in
                        let notes = try view.find(HealthLegend.self).findAll(InlineNote.self)
                        actual.append(try notes.map { try $0.find(ViewType.Text.self).string() })
                    }
                }

                #expect(actual == [HealthLegendScene.byTheNight.expectedLines, HealthLegendScene.byTheWeek.expectedLines])
            }
        }
    }

    @Test func withoutSleepOrHeartRateVariabilityNothingExplainsThem() async throws {
        let scene = HealthLegendScene.nothing
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let place = BarometerService::Coordinate(latitude: 39.74, longitude: -104.99)
                let weather = ([0, 1, 2, 3, 4, 5, 6] + scene.earlierHours).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour % 7), unit: UnitPressure.hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 60 + Double(hour % 7), unit: .fahrenheit), relativeHumidity: 50 + Double(hour % 7)
                        ),
                        airQuality: AirQuality(usAirQualityIndex: 30 + Double(hour % 7))
                    )
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let forecast = WeatherForecast(readings: (0 ..< 96).map { (hour: Int) -> PressureReading in
                    PressureReading(
                        pressure: Measurement(value: 1_009 - Double(hour), unit: UnitPressure.hectopascals),
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        source: .forecast,
                        location: place,
                        conditions: WeatherConditions(
                            temperature: Measurement(value: 55 - Double(hour), unit: .fahrenheit),
                            relativeHumidity: 67 + Double(hour % 4)
                        )
                    )
                })
                let air = (0 ..< 96).map { (hour: Int) -> AirQualityReading in
                    AirQualityReading(
                        timestamp: threePM.addingTimeInterval(Double(hour) * 3_600),
                        airQuality: AirQuality(usAirQualityIndex: 45 + Double(hour % 4))
                    )
                }
                let forecastService = MockWeatherForecastService()
                given(forecastService).hourlyForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { forecast }.eraseToAnyUnitOfWork()
                }
                let airQualityService = MockAirQualityForecastService()
                given(airQualityService).hourlyAirQualityForecast(at: .any, from: .any).willProduce { _, _ in
                    DeferredTask { air }.eraseToAnyUnitOfWork()
                }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                // Each day's night, 11:00 PM to 6:12 AM, and its heart rate variability of 48 ms.
                let midnight = Date(timeIntervalSince1970: 1_797_292_800)
                let days = (0 ..< scene.recordedDays).map { midnight.addingTimeInterval(Double(-$0) * 86_400) }
                let sleep = days.map { HealthSample(start: $0.addingTimeInterval(-3_600), end: $0.addingTimeInterval(22_320), value: 1) }
                let heart = days.map { HealthSample(start: $0, end: $0.addingTimeInterval(3_600), value: 48) }
                let samples = HealthSamples([
                    .sleep: scene.quantities.contains(.sleep) ? sleep : [],
                    .heartRateVariability: scene.quantities.contains(.heartRateVariability) ? heart : []
                ])
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).healthSamples(of: .any, in: .any).willProduce { _, _ in DeferredTask { samples }.eraseToAnyUnitOfWork() }
                let barometerService = MockBarometerService()
                given(barometerService).isAvailable.willReturn(true)
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(TestClock()) }
                Container.weatherForecastService.register { forecastService }
                Container.airQualityForecastService.register { airQualityService }
                Container.barometerService.register { barometerService }
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))).execute()
                var actualButton: Bool?
                var actualLegend: Bool?

                let sut = HistoryView(optionalFeatures: [.allWeatherChart])
                // The polls below run off the main actor, so they hold the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let air = try view.find(viewWithAccessibilityIdentifier: "airQualityKey").accessibilityValue().string()
                            guard air.contains("Then the forecast"),
                                  try view.find(OverlaidChart.self).actualView().plot.health.map(\.quantity) == scene.quantities
                            else { throw InspectionError.notSupported("Not drawn yet") }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await inspection.inspect { view in
                        actualButton = (try? view.find(viewWithAccessibilityIdentifier: "healthLegendButton")) != nil
                        actualLegend = (try? view.find(HealthLegend.self)) != nil
                    }
                }

                #expect(actualButton == false)
                #expect(actualLegend == false)
            }
        }
    }

    @Test(
        "The button that explains the marks gets no less than 44 points each way, whatever the text size",
        arguments: [DynamicTypeSize.xSmall, .large, .xxxLarge, .accessibility5]
    )
    func theButtonGetsNoLessThan44Points(textSize: DynamicTypeSize) {
        let expectedLeast: CGFloat = 44
        let sut = UIHostingController(rootView: HealthLegendButton(label: "How to read sleep", isOpen: .constant(false)).dynamicTypeSize(textSize))

        let actual = sut.sizeThatFits(in: .zero)

        #expect(actual.width >= expectedLeast)
        #expect(actual.height >= expectedLeast)
    }
}

/// The Health data the chart draws, and what its legend says.
enum HealthLegendScene: CaseIterable, Sendable {
    /// A week with a usual value.
    case byTheNight
    /// The whole history, long enough for a mark a week.
    case byTheWeek
    /// Sleep alone.
    case sleepAlone
    /// Heart rate variability alone.
    case heartRateVariabilityAlone
    /// Three nights, too few for a usual value.
    case ofFewNights
    /// Neither.
    case nothing

    var period: HistoryPeriod {
        self == .byTheWeek ? .all : .week
    }

    /// How many hours before now the history holds weather, beside its last six.
    var earlierHours: [Int] {
        self == .byTheWeek ? [120 * 24] : []
    }

    var recordedDays: Int {
        switch self {
        case .byTheNight, .sleepAlone, .heartRateVariabilityAlone: 20
        case .byTheWeek: 60
        case .ofFewNights: 3
        case .nothing: 0
        }
    }

    var quantities: [HealthSeries.Quantity] {
        switch self {
        case .byTheNight, .byTheWeek, .ofFewNights: [.sleep, .heartRateVariability]
        case .sleepAlone: [.sleep]
        case .heartRateVariabilityAlone: [.heartRateVariability]
        case .nothing: []
        }
    }

    var expectedLabel: String {
        switch self {
        case .sleepAlone: "How to read sleep"
        case .heartRateVariabilityAlone: "How to read heart rate variability"
        case .byTheNight, .byTheWeek, .ofFewNights, .nothing: "How to read sleep and heart rate variability"
        }
    }

    var expectedLines: [String] {
        let nights = ["Sleep: a bar a night, as tall as the hours asleep.", "Left edge asleep, right awake. No bar: no data."]
        let measurement = "Heart rate variability: how much the time between heartbeats varies, in milliseconds (ms)."
        let days = [measurement, "Line: one day's average. No line: no data."]
        let usual = ["Thin line: your usual, from the 30 days before.", "Stronger color: at least a fifth below it."]
        let reason = "Here to compare with weather and migraines."
        switch self {
        case .byTheNight: return nights + days + usual + ["Touch the graph for that night's or day's value.", reason]
        case .byTheWeek:
            return ["Sleep: a bar a week, the average night's hours.", "Edges: the week's start and end. No bar: no data."]
                + [measurement, "Line: one week's average. No line: no data."] + usual + ["Touch the graph for that week's average.", reason]
        case .sleepAlone: return nights + usual + ["Touch the graph for that night's value.", reason]
        case .heartRateVariabilityAlone: return days + usual + ["Touch the graph for that day's value.", reason]
        case .ofFewNights: return nights + days + ["Touch the graph for that night's or day's value.", reason]
        case .nothing: return []
        }
    }
}

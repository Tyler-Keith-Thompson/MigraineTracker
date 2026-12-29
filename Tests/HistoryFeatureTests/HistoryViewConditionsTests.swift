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
import PressureTimelineModule
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// The weather's temperature and humidity lines, and the air quality index's, under the pressure's. The pressure history and the
// log are the real ones, in memory. The wall clock is a mock at Tuesday, December 15, 2026,
// 3:52 PM UTC (1_797_349_920); 2:00 PM is 1_797_343_200. Each line chart is found by its
// accessibility identifier, and the marks it draws through its panel.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewConditionsTests {
    // Each hour of the last day: 10 to 14 °C, 40 to 60 percent and an index of 30 to 60.
    @Test func theConditionAndAirQualityLinesDrawTheWeathersConditionsInThePersonsUnitMarkingEachMigraine() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 24).map { (hour: Int) -> PressureReading in
                    let celsius = 10 + Double(hour % 5)
                    let humidity = 40 + Double(hour % 3) * 10
                    let index = 30 + Double(hour % 4) * 10
                    return PressureReading(
                        pressure: Measurement(value: 1_013, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather,
                        conditions: WeatherConditions(temperature: Measurement(value: celsius, unit: .celsius), relativeHumidity: humidity),
                        airQuality: AirQuality(pm25: 8, usAirQualityIndex: index)
                    )
                }
                let migraine = now - 3_600
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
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
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: migraine)).execute()
                let expectedValues = [
                    "From 10 to 14 degrees Celsius. 1 migraine marked.", "From 40 to 60 percent. 1 migraine marked.",
                    "From 30 to 60, moderate. Higher is worse. 1 migraine marked."
                ]
                let expectedLabels = [
                    "Temperature over time, past week", "Relative humidity over time, past week", "US Air Quality Index over time, past week"
                ]
                let expectedMarks = [[migraine], [migraine], [migraine]]
                let expectedCaptions = [
                    "Temperature in °C. Upright: migraines", "Relative humidity in %. Upright: migraines",
                    "US Air Quality Index, 0 to 500, higher is worse. Upright: migraines"
                ]
                let charts = [("Temperature", "temperatureTimeline"), ("Humidity", "humidityTimeline"), ("Air", "airQualityTimeline")]
                var actualValues: [String] = []
                var actualLabels: [String] = []
                var actualMarks: [[Date]] = []
                var actualCaptions: [String] = []

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(button: "Temperature").tap()
                            _ = try view.find { chart in
                                try chart.accessibilityIdentifier() == "temperatureTimeline"
                                    && chart.accessibilityValue().string() == expectedValues[0]
                            }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    for (chip, identifier) in charts {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            let chart = try view.find(viewWithAccessibilityIdentifier: identifier)
                            actualValues.append(try chart.accessibilityValue().string())
                            actualLabels.append(try chart.accessibilityLabel().string())
                            actualMarks.append(try view.find(ConditionTimelinePanel.self).actualView().marks.marked.map(\.start))
                            actualCaptions.append(contentsOf: expectedCaptions.filter { (try? view.find(text: $0)) != nil })
                        }
                    }
                }

                #expect(actualValues == expectedValues)
                #expect(actualLabels == expectedLabels)
                #expect(actualMarks == expectedMarks)
                #expect(actualCaptions == expectedCaptions)
            }
        }
    }

    // 20 °C is 68 °F.
    @Test func theTemperatureLineIsInTheUnitThePersonPicked() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = [
                    PressureReading(
                        pressure: Measurement(value: 1_013, unit: .hectopascals),
                        timestamp: now - 3_600,
                        source: .weather,
                        conditions: WeatherConditions(temperature: Measurement(value: 20, unit: .celsius))
                    )
                ]
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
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
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                let expectedValue = "All at 68 degrees Fahrenheit. No migraines in this period."
                var actualCaption: Bool?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(button: "Temperature").tap()
                            _ = try view.find { chart in
                                try chart.accessibilityIdentifier() == "temperatureTimeline" && chart.accessibilityValue().string() == expectedValue
                            }
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await sut.inspection.inspect { view in
                        actualCaption = (try? view.find(text: "Temperature in °F")) != nil
                    }
                }

                #expect(actualCaption == true)
            }
        }
    }

    // 2:00 PM holds 12 °C, 55 percent and an index of 42, which the EPA calls good. Each chart picked
    // after starts with no moment.
    @Test func aSelectedMomentShowsTheWeathersTemperatureHumidityAndAirQualityInTheCalloutUntilAnotherChartIsPicked() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let weather = [
                    PressureReading(
                        pressure: Measurement(value: 1_010, unit: .hectopascals),
                        timestamp: twoPM,
                        source: .weather,
                        conditions: WeatherConditions(temperature: Measurement(value: 12, unit: .celsius), relativeHumidity: 55),
                        airQuality: AirQuality(usAirQualityIndex: 42)
                    ),
                    PressureReading(
                        pressure: Measurement(value: 1_011, unit: .hectopascals),
                        timestamp: twoPM + 3_600,
                        source: .weather,
                        conditions: WeatherConditions(temperature: Measurement(value: 13, unit: .celsius), relativeHumidity: 50),
                        airQuality: AirQuality(usAirQualityIndex: 51)
                    )
                ]
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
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
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: now - 86_400 * 2)).execute()
                // The humidity chart's own value under the callout's time, then the others behind "All readings".
                let expectedRows = ["55%", "Temperature", "12°C", "Air quality", "42, Good"]
                let expectedStarts: [Date?] = [twoPM, nil, nil]
                let expectedValue = "December 15, 2026, 2:00\u{2009}–\u{2009}3:00\u{202F}PM. Weather sea-level pressure 1010 hectopascals, "
                    + "not enough readings for a change over 3 hours. Phone barometer pressure, no reading. "
                    + "Temperature 12 degrees Celsius. Relative humidity 55 percent. US Air Quality Index 42, good. No migraine started."
                var actualRows: [String]?
                var actualStarts: [Date?]?
                var actualValue: String?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(button: "Humidity").tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "humidityTimeline")
                            _ = try view.find(viewWithAccessibilityLabel: "Your log (1)")
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await sut.inspection.inspect { view in
                        let panel = try view.find(ConditionTimelinePanel.self)
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "allReadings").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        let texts = try view.find(MomentCallout.self).findAll(ViewType.Text.self).map { try $0.string() }
                        let others = texts.firstIndex(of: "Temperature").map { Array(texts[$0 ..< min($0 + 4, texts.count)]) } ?? []
                        actualRows = Array(texts.dropFirst().prefix(1)) + others
                        actualStarts = [try view.find(ConditionTimelinePanel.self).actualView().selected?.interval.start]
                        actualValue = try view.find(viewWithAccessibilityIdentifier: "humidityTimeline").accessibilityValue().string()
                    }
                    for chip in ["Temperature", "Air"] {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            actualStarts?.append(try view.find(ConditionTimelinePanel.self).actualView().selected?.interval.start)
                        }
                    }
                }

                #expect(actualRows == expectedRows)
                #expect(actualStarts == expectedStarts)
                #expect(actualValue == expectedValue)
            }
        }
    }

    @Test func aPeriodWithNoConditionsSaysSoInPlaceOfEachConditionsLine() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = [
                    PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: now - 3_600, source: .weather)
                ]
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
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
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                let expectedSentences = [
                    "No temperature data for this period yet.", "No humidity data for this period yet.", "No air quality data for this period yet."
                ]
                let expectedTitles = ["Temperature", "Humidity", "Air quality"]
                var actualSentences: [String] = []
                var actualTitles: [String] = []
                var actualCharts: [Bool] = []

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    let charts = [("Temperature", "temperatureTimeline"), ("Humidity", "humidityTimeline"), ("Air", "airQualityTimeline")]
                    for (chip, identifier) in charts {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            actualSentences.append(contentsOf: expectedSentences.filter { (try? view.find(text: $0)) != nil })
                            actualTitles.append(try view.find(ChartHeader.self).actualView().title)
                            actualCharts.append((try? view.find(viewWithAccessibilityIdentifier: identifier)) != nil)
                        }
                    }
                }

                #expect(actualSentences == expectedSentences)
                #expect(actualTitles == expectedTitles)
                #expect(actualCharts == [false, false, false])
            }
        }
    }

    @Test func theButtonHidesTheMarksOnAConditionsLineTooAndShowsThemAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = [7_200.0, 3_600].map { ago in
                    PressureReading(
                        pressure: Measurement(value: 1_010, unit: .hectopascals),
                        timestamp: now - ago,
                        source: .weather,
                        conditions: WeatherConditions(temperature: Measurement(value: 5, unit: .celsius), relativeHumidity: 80)
                    )
                }
                let migraine = now - 5_400
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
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
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: migraine)).execute()
                let hiddenValue = "All at 80 percent. Migraines hidden."
                let expectedHidden: [[Date]] = [[]]
                let expectedShown = [[migraine]]
                var actualHidden: [[Date]]?
                var actualHiddenValue: String?
                var actualShownAgain: [[Date]]?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(button: "Humidity").tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "humidityTimeline")
                            _ = try view.find(button: "Hide migraines")
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Hide migraines").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualHidden = try view.findAll(ConditionTimelinePanel.self).map { try $0.actualView().marks.marked.map(\.start) }
                        actualHiddenValue = try view.find(viewWithAccessibilityIdentifier: "humidityTimeline").accessibilityValue().string()
                        try view.find(button: "Show migraines").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualShownAgain = try view.findAll(ConditionTimelinePanel.self).map { try $0.actualView().marks.marked.map(\.start) }
                    }
                }

                #expect(actualHidden == expectedHidden)
                #expect(actualHiddenValue == hiddenValue)
                #expect(actualShownAgain == expectedShown)
            }
        }
    }

    // VoiceOver's swipe up on the humidity line selects the first moment, 2:00 PM, which every chart
    // picked after it, the humidity's again included, starts without.
    @Test func voiceOverStepsTheSelectionOnAConditionsLineAndAnotherChartStartsWithout() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let weather = [twoPM, twoPM + 3_600].map { time in
                    PressureReading(
                        pressure: Measurement(value: 1_010, unit: .hectopascals),
                        timestamp: time,
                        source: .weather,
                        conditions: WeatherConditions(relativeHumidity: 70)
                    )
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.celsius)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.useProduction()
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
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(weather).execute()
                let expectedPressureStarts: [Date?] = [nil, nil]
                let expectedConditionStarts: [Date?] = [twoPM, nil, nil, nil]
                var actualPressureStarts: [Date?]?
                var actualConditionStarts: [Date?]?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(button: "Humidity").tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "humidityTimeline")
                        }) != nil,
                        timeout: .seconds(10)
                    )
                    try await sut.inspection.inspect { view in
                        let panel = try #require(try view.findAll(ConditionTimelinePanel.self).first {
                            try $0.actualView().timeline.condition == .relativeHumidity
                        })
                        try panel.actualView().adjust(.increment)
                    }
                    var pressureStarts: [Date?] = []
                    var conditionStarts: [Date?] = []
                    try await sut.inspection.inspect { view in
                        conditionStarts += try view.findAll(ConditionTimelinePanel.self).map { try $0.actualView().selected?.interval.start }
                    }
                    for chip in ["Pressure", "Barometer", "Temperature", "Humidity", "Air"] {
                        try await sut.inspection.inspect { view in
                            try view.find(button: chip).tap()
                        }
                        try await sut.inspection.inspect { view in
                            pressureStarts += try view.findAll(PressureTimelinePanel.self).map { try $0.actualView().selected?.interval.start }
                            conditionStarts += try view.findAll(ConditionTimelinePanel.self).map { try $0.actualView().selected?.interval.start }
                        }
                    }
                    actualPressureStarts = pressureStarts
                    actualConditionStarts = conditionStarts
                }

                #expect(actualPressureStarts == expectedPressureStarts)
                #expect(actualConditionStarts == expectedConditionStarts)
            }
        }
    }
}

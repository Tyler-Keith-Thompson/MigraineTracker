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
// The pressure history and the log are the real ones, in memory, holding a week of the weather's
// hourly pressure, half an hour of the barometer's and three migraines, one of them before the week.
// The wall clock is a mock at Tuesday, December 15, 2026, 3:52 PM UTC. The list and the charts are
// read apart after the screen appears, so the test inspects until both show. Each line chart is
// found by its accessibility identifier, and the marks it draws through its panel.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewTimelineTests {
    @Test func bothLineChartsMarkEachMigraineInThePeriodAndNoneBeforeIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 168).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_013 + Double(hour % 5), unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                let barometer = (1 ... 30).map { minute in
                    PressureReading(
                        pressure: Measurement(value: 1_001, unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-minute) * 60),
                        source: .barometer
                    )
                }
                let inWeek = [now - 2 * 86_400, now - 3_600]
                let beforeWeek = now - 10 * 86_400
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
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
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                for start in inWeek + [beforeWeek] {
                    try await Container.migraineLogStore().append(MigraineEntry(start: start)).execute()
                }
                let expectedMarks: Set<Date> = Set(inWeek)
                let expectedWeatherValue = "From 1013 to 1017 hectopascals. 2 migraines marked."
                let expectedBarometerValue = "All at 1001 hectopascals. 2 migraines marked."
                var actualWeatherMarks: [Date]?
                var actualBarometerMarks: [Date]?
                var actualBarometerValue: String?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find { chart in
                                try chart.accessibilityIdentifier() == "weatherTimeline"
                                    && chart.accessibilityValue().string() == expectedWeatherValue
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualWeatherMarks = try view.find(PressureTimelinePanel.self).actualView().marks.marked.map(\.start)
                        try view.find(button: "Barometer").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualBarometerMarks = try view.find(PressureTimelinePanel.self).actualView().marks.marked.map(\.start)
                        actualBarometerValue = try view.find(viewWithAccessibilityIdentifier: "barometerTimeline").accessibilityValue().string()
                    }
                }

                #expect(actualWeatherMarks.map(Set.init) == expectedMarks)
                #expect(actualWeatherMarks?.count == expectedMarks.count)
                #expect(actualBarometerMarks.map(Set.init) == expectedMarks)
                #expect(actualBarometerMarks?.count == expectedMarks.count)
                #expect(actualBarometerValue == expectedBarometerValue)
            }
        }
    }

    @Test func theButtonHidesTheMarksOnTheChartAndShowsThemAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let readings = [
                    PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: now - 7_200, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: now - 3_600, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_001, unit: .hectopascals), timestamp: now - 60, source: .barometer)
                ]
                let migraine = now - 5_400
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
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
                try await Container.pressureHistoryStore().append(readings).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: migraine)).execute()
                let shownValue = "From 1010 to 1012 hectopascals. 1 migraine marked."
                let hiddenValue = "From 1010 to 1012 hectopascals. Migraines hidden."
                let expectedShown = [[migraine]]
                let expectedHidden: [[Date]] = [[]]
                var actualHidden: [[Date]]?
                var actualHiddenValue: String?
                var actualShowButton: Bool?
                var actualShownAgain: [[Date]]?
                var actualShownAgainValue: String?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find { chart in
                                try chart.accessibilityIdentifier() == "weatherTimeline" && chart.accessibilityValue().string() == shownValue
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Hide migraines").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualHidden = try view.findAll(PressureTimelinePanel.self).map { try $0.actualView().marks.marked.map(\.start) }
                        actualHiddenValue = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline").accessibilityValue().string()
                        actualShowButton = (try? view.find(button: "Show migraines")) != nil
                        try view.find(button: "Show migraines").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualShownAgain = try view.findAll(PressureTimelinePanel.self).map { try $0.actualView().marks.marked.map(\.start) }
                        actualShownAgainValue = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline").accessibilityValue().string()
                    }
                }

                #expect(actualHidden == expectedHidden)
                #expect(actualHiddenValue == hiddenValue)
                #expect(actualShowButton == true)
                #expect(actualShownAgain == expectedShown)
                #expect(actualShownAgainValue == shownValue)
            }
        }
    }

    @Test func aPeriodWithNoReadingsDrawsNoLineAndNoButton() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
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
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))).execute()
                let nothing = "No weather data for this period yet."
                var actualLines: Int?
                var actualButton: Bool?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(text: nothing)
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLines = view.findAll(where: { (try? $0.accessibilityIdentifier().hasSuffix("Timeline")) == true }).count
                        actualButton = (try? view.find(viewWithAccessibilityIdentifier: "migraineMarkers")) != nil
                    }
                }

                #expect(actualLines == 0)
                #expect(actualButton == false)
            }
        }
    }

    @Test func aLogThatCannotBeReadMarksNoMigrainesAndSaysTheyCannotBeShown() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let readings = [
                    PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: now - 7_200, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: now - 3_600, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_001, unit: .hectopascals), timestamp: now - 60, source: .barometer)
                ]
                let migraineLog = MockMigraineLogStore()
                given(migraineLog).entries(in: .any).willProduce { _ in
                    DeferredTask<[MigraineEntry]> { throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork()
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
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
                Container.announcementService.useProduction()
                try await Container.pressureHistoryStore().append(readings).execute()
                let failedLog = "Your migraines can't be shown right now. Try again later."
                let expectedWeatherValue = "From 1010 to 1012 hectopascals. Migraines can't be shown right now."
                let expectedBarometerValue = "All at 1001 hectopascals. Migraines can't be shown right now."
                let expectedMarks: [[Date]] = [[]]
                var actualWeatherValue: String?
                var actualBarometerValue: String?
                var actualMarks: [[Date]]?
                var actualButton: Bool?
                var actualCaptions: [String]?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(text: failedLog)
                            _ = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualWeatherValue = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline").accessibilityValue().string()
                        actualMarks = try view.findAll(PressureTimelinePanel.self).map { try $0.actualView().marks.marked.map(\.start) }
                        actualButton = (try? view.find(viewWithAccessibilityIdentifier: "migraineMarkers")) != nil
                        actualCaptions = try view.findAll(ViewType.Text.self).map { try $0.string() }.filter { $0.hasPrefix("Pressure in") }
                        try view.find(button: "Barometer").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualBarometerValue = try view.find(viewWithAccessibilityIdentifier: "barometerTimeline").accessibilityValue().string()
                    }
                }

                #expect(actualWeatherValue == expectedWeatherValue)
                #expect(actualBarometerValue == expectedBarometerValue)
                let actualCaptionNamingMigraines = actualCaptions?.contains { $0.contains("migraines") }
                #expect(actualMarks == expectedMarks)
                #expect(actualButton == false)
                #expect(actualCaptions?.count == expectedMarks.count)
                #expect(actualCaptionNamingMigraines == false)
            }
        }
    }

    @Test func theChipsAndTheChartComeFirstThenTheMarksButtonThenTheHistogramsUnderTheirHeadingThenTheLogsRow() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let readings = [
                    PressureReading(
                        pressure: Measurement(value: 1_010, unit: .hectopascals),
                        timestamp: now - 7_200,
                        source: .weather,
                        conditions: WeatherConditions(temperature: Measurement(value: 5, unit: .celsius), relativeHumidity: 80)
                    ),
                    PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: now - 3_600, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_001, unit: .hectopascals), timestamp: now - 60, source: .barometer)
                ]
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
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
                try await Container.pressureHistoryStore().append(readings).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: now - 3_600)).execute()
                let heading = "Time at each pressure"
                let named: Set<String> = [
                    "historySeries", "weatherTimeline", "migraineMarkers", "histograms", "weatherHistogram", "barometerHistogram", "yourLog"
                ]
                let expectedOrder = [
                    "historySeries", "weatherTimeline", "migraineMarkers", "histograms", "weatherHistogram", "barometerHistogram", "yourLog"
                ]
                let expectedLabelHistograms = 0
                var actualOrder: [String]?
                var actualHeadingIsHeader: Bool?
                var actualLabelHistograms: Int?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "histograms").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "histograms").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram")
                            _ = try view.find(viewWithAccessibilityIdentifier: "migraineMarkers")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        // Depth first, so in the order the screen stacks them, whatever their nesting.
                        func name(of found: InspectableView<ViewType.ClassifiedView>) -> String? {
                            if let identifier = try? found.accessibilityIdentifier(), named.contains(identifier) {
                                return identifier
                            }
                            return nil
                        }
                        // The chips share one identifier, so a name found twice in a row counts once.
                        let names = view.findAll { name(of: $0) != nil }.compactMap(name)
                        actualOrder = names.enumerated().filter { $0.offset == 0 || names[$0.offset - 1] != $0.element }.map(\.element)
                        let label = try view.find(viewWithAccessibilityIdentifier: "histograms")
                        actualHeadingIsHeader = try label.find(text: heading).accessibilityTraits().contains(.isHeader)
                        actualLabelHistograms = label.findAll(where: { (try? $0.accessibilityIdentifier().hasSuffix("Histogram")) == true }).count
                    }
                }

                #expect(actualOrder == expectedOrder)
                #expect(actualHeadingIsHeader == true)
                #expect(actualLabelHistograms == expectedLabelHistograms)
            }
        }
    }

    @Test func eachHistogramNamesItsRangesHighestFirstWithTheirShareOfTheTime() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let readings = [
                    PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: now - 7_200, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: now - 3_600, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_001, unit: .hectopascals), timestamp: now - 60, source: .barometer)
                ]
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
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
                try await Container.pressureHistoryStore().append(readings).execute()
                let expected = ["1012–1013 hPa", "50%", "1011–1012 hPa", "0%", "1010–1011 hPa", "50%"]
                var actual: [String]?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "histograms").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "histograms").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "weatherHistogram")
                            .findAll(ViewType.Text.self)
                            .map { try $0.string() }
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test(arguments: [PressureSource.weather, .barometer])
    func aSourceWithNoReadingsSaysSoInPlaceOfItsLineAndHasNoHistogram(_ empty: PressureSource) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = [
                    PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: now - 7_200, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: now - 3_600, source: .weather)
                ]
                let barometer = [
                    PressureReading(pressure: Measurement(value: 1_001, unit: .hectopascals), timestamp: now - 60, source: .barometer)
                ]
                let readings = empty == .weather ? barometer : weather
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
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
                try await Container.pressureHistoryStore().append(readings).execute()
                let nothing = empty == .weather
                    ? "No weather data for this period yet."
                    : "No barometer readings in this period. The app reads the barometer while it's open."
                let heading = "Time at each pressure"
                let expectedTimelines = empty == .weather ? ["barometerTimeline"] : ["weatherTimeline"]
                let expectedHistograms = empty == .weather ? ["barometerHistogram"] : ["weatherHistogram"]
                let expectedSentences = 1
                let (emptyChip, otherChip) = empty == .weather ? ("Pressure", "Barometer") : ("Barometer", "Pressure")
                var actualTimelines: [String]?
                var actualHistograms: [String]?
                var actualSentences: Int?
                var actualHeading: Bool?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "histograms").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "histograms").button().tap()
                            }
                            try view.find(button: emptyChip).tap()
                            _ = try view.find(text: nothing)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualHistograms = view.findAll(where: { (try? $0.accessibilityIdentifier().hasSuffix("Histogram")) == true })
                            .compactMap { try? $0.accessibilityIdentifier() }
                        actualSentences = view.findAll(ViewType.Text.self, where: { (try? $0.string()) == nothing }).count
                        actualHeading = (try? view.find(text: heading)) != nil
                        try view.find(button: otherChip).tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualTimelines = view.findAll(where: { (try? $0.accessibilityIdentifier().hasSuffix("Timeline")) == true })
                            .compactMap { try? $0.accessibilityIdentifier() }
                    }
                }

                #expect(actualTimelines == expectedTimelines)
                #expect(actualHistograms == expectedHistograms)
                #expect(actualSentences == expectedSentences)
                #expect(actualHeading == true)
            }
        }
    }

    @Test func withNeitherSourcesReadingsEachLineSaysSoAndNoHeadingOrHistogramShows() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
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
                let weather = "No weather data for this period yet."
                let barometer = "No barometer readings in this period. The app reads the barometer while it's open."
                let heading = "Time at each pressure"
                var actualWeather: Bool?
                var actualBarometer: Bool?
                var actualHeading: Bool?
                var actualHistograms: Int?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: weather)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualWeather = (try? view.find(PressureTimelinePanel.self).find(text: weather)) != nil
                        actualHeading = (try? view.find(text: heading)) != nil
                        actualHistograms = view.findAll(where: { (try? $0.accessibilityIdentifier().hasSuffix("Histogram")) == true }).count
                        try view.find(button: "Barometer").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualBarometer = (try? view.find(PressureTimelinePanel.self).find(text: barometer)) != nil
                    }
                }

                #expect(actualWeather == true)
                #expect(actualBarometer == true)
                #expect(actualHeading == false)
                #expect(actualHistograms == 0)
            }
        }
    }
}

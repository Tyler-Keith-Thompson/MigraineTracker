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
// The pressure history is a mock wherever the test pins the span the screen asks it for, or makes the
// read fail, and otherwise the real one in memory; the log is the real one, empty unless a test lists
// migraines. The wall clock is a mock at Tuesday, December 15, 2026, 3:52 PM UTC, and the calendar
// UTC's, so the periods' spans are fixed. The charts are read after the screen appears, and again when
// the period changes, so the test inspects until what it waits for shows. Each chart is found by its
// accessibility identifier.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewPressureTests {
    @Test func theChartsReadThePastWeekToStartAndThePastDayOnceDayIsTapped() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let stored = [
                    PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: now - 3 * 86_400, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: now - 7_200, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_013.2, unit: .hectopascals), timestamp: now - 3_600, source: .weather),
                    PressureReading(pressure: Measurement(value: 990, unit: .hectopascals), timestamp: now - 600, source: .barometer)
                ]
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { interval in
                    DeferredTask { stored.filter { interval.contains($0.timestamp) }.map(PressureHistoryEntry.reading) }.eraseToAnyUnitOfWork()
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.register { historyStore }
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
                let expectedWeek = DateInterval(start: now - 7 * 86_400, end: now)
                let expectedDay = DateInterval(start: now - 86_400, end: now)
                let expectedWeekLabel = "Weather sea-level pressure, past week"
                let expectedWeekValue = "From 1000 to 1013 hectopascals. Most often 1013 to 1014 hectopascals, 2 hours."
                let expectedDayLabel = "Weather sea-level pressure, past day"
                let expectedDayValue = "All at 1013 hectopascals, 2 hours."
                var actualWeekValue: String?
                var actualDayValue: String?
                var actualDaySelected: Bool?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, calendar.timeZone)
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "histograms").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "histograms").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityLabel: expectedWeekLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualWeekValue = try view.find(viewWithAccessibilityIdentifier: "weatherHistogram").accessibilityValue().string()
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.day)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "histograms").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "histograms").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityLabel: expectedDayLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualDayValue = try view.find(viewWithAccessibilityIdentifier: "weatherHistogram").accessibilityValue().string()
                        actualDaySelected = try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker()
                            .selectedValue(HistoryPeriod.self) == .day
                    }
                }

                #expect(actualWeekValue == expectedWeekValue)
                #expect(actualDayValue == expectedDayValue)
                #expect(actualDaySelected == true)
                verify(historyStore).entries(in: .value(expectedWeek)).called(.once)
                verify(historyStore).entries(in: .value(expectedDay)).called(.once)
            }
        }
    }

    // Opened by the store when the screen asks it for the span the test expects, which shows the tap
    // reached the read.
    @Test(arguments: [HistoryPeriod.month, .all])
    func eachPeriodReadsItsSpanUpToNow(_ period: HistoryPeriod) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let expected = switch period {
                case .month: DateInterval(start: now - 30 * 86_400, end: now)
                default: DateInterval(start: .distantPast, end: now)
                }
                let asked = SingleValueSubject<Void>()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { interval in
                    DeferredTask {
                        if interval == expected {
                            try? asked.send()
                        }
                        return [PressureHistoryEntry]()
                    }.eraseToAnyUnitOfWork()
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.register { historyStore }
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

                let sut = HistoryView()
                try await ViewHosting.host(sut.environment(\.calendar, calendar)) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: period)
                    }
                    try await wait(until: asked.isCompleted, timeout: .seconds(5))
                }

                verify(historyStore).entries(in: .value(expected)).called(.once)
            }
        }
    }

    // The week's read stands for a store fetch that runs on once cancelled: it waits at a gate in a
    // task of its own, which the tap's cancellation doesn't reach, so the week's outcome arrives only
    // after Day's chart shows, when the test opens the gate.
    @Test func thePeriodTappedKeepsItsChartWhenTheReadOfThePeriodBeforeItEndsLater() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let stored = [
                    PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: now - 3 * 86_400, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: now - 7_200, source: .weather),
                    PressureReading(pressure: Measurement(value: 1_013.2, unit: .hectopascals), timestamp: now - 3_600, source: .weather)
                ]
                let week = DateInterval(start: now - 7 * 86_400, end: now)
                let day = DateInterval(start: now - 86_400, end: now)
                let weekAsked = SingleValueSubject<Void>()
                let weekCancelled = SingleValueSubject<Void>()
                let releaseWeek = SingleValueSubject<Void>()
                let weekEnded = SingleValueSubject<Void>()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { interval in
                    DeferredTask {
                        if interval == week {
                            try? weekAsked.send()
                            await withTaskCancellationHandler {
                                await Task { try? await releaseWeek.execute() }.value
                            } onCancel: {
                                try? weekCancelled.send()
                            }
                            try? weekEnded.send()
                        }
                        return stored.filter { interval.contains($0.timestamp) }.map(PressureHistoryEntry.reading)
                    }.eraseToAnyUnitOfWork()
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.pressureHistoryStore.register { historyStore }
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
                let expectedLabel = "Weather sea-level pressure, past day"
                let expectedValue = "All at 1013 hectopascals, 2 hours."
                let failure = "The pressure history can't be shown right now. Try again later."
                var actualLabel: String?
                var actualValue: String?
                var actualFailure: Bool?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.calendar, calendar)
                        .environment(\.timeZone, calendar.timeZone)
                ) {
                    try await wait(until: weekAsked.isCompleted, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.day)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "histograms").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "histograms").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityLabel: expectedLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: weekCancelled.isCompleted, timeout: .seconds(5))
                    try releaseWeek.send()
                    try await wait(until: weekEnded.isCompleted, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        let chart = try? view.find(viewWithAccessibilityIdentifier: "weatherHistogram")
                        actualLabel = try? chart?.accessibilityLabel().string()
                        actualValue = try? chart?.accessibilityValue().string()
                        actualFailure = (try? view.find(text: failure)) != nil
                    }
                }

                #expect(actualLabel == expectedLabel)
                #expect(actualValue == expectedValue)
                #expect(actualFailure == false)
                verify(historyStore).entries(in: .value(week)).called(.once)
                verify(historyStore).entries(in: .value(day)).called(.once)
            }
        }
    }

    // The screen is hosted in a view that takes it away while the week's read waits at its gate. The
    // read waits in a task of its own, as a store fetch runs on once cancelled, and ends only when the
    // test opens the gate, after the screen has gone and cancelled it.
    @Test func leavingTheScreenWhileTheChartsAreReadCancelsTheReadAndReadsNothingMore() async throws {
        final class Presence: ObservableObject {
            @Published var isShown = true
        }
        struct Host: View {
            let screen: HistoryView
            @ObservedObject var presence: Presence

            var body: some View {
                if presence.isShown {
                    screen
                }
            }
        }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let asked = SingleValueSubject<Void>()
                let cancelled = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let ended = SingleValueSubject<Void>()
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask {
                        try? asked.send()
                        await withTaskCancellationHandler {
                            await Task { try? await release.execute() }.value
                        } onCancel: {
                            try? cancelled.send()
                        }
                        try? ended.send()
                        return [PressureHistoryEntry]()
                    }.eraseToAnyUnitOfWork()
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.pressureHistoryStore.register { historyStore }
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
                let presence = Presence()

                let sut = HistoryView()
                let host = Host(screen: sut, presence: presence)
                try await ViewHosting.host(host) {
                    try await wait(until: asked.isCompleted, timeout: .seconds(5))
                    presence.isShown = false
                    try await wait(until: cancelled.isCompleted, timeout: .seconds(5))
                    try release.send()
                    try await wait(until: ended.isCompleted, timeout: .seconds(5))
                }
                let actual = cancelled.isCompleted

                #expect(actual)
                verify(historyStore).entries(in: .any).called(.once)
            }
        }
    }

    @Test func eachChartTellsVoiceOverItsNamePeriodRangeAndMostCommonPressure() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = [29.80, 29.96, 29.95, 29.97, 30.12].enumerated().map { hour, pressure in
                    PressureReading(
                        pressure: Measurement(value: pressure, unit: .inchesOfMercury),
                        timestamp: now - Double(hour + 1) * 3_600,
                        source: .weather
                    )
                }
                let barometer = [29.51, 29.52].enumerated().map { minute, pressure in
                    PressureReading(
                        pressure: Measurement(value: pressure, unit: .inchesOfMercury),
                        timestamp: now - Double(minute + 1) * 60,
                        source: .barometer
                    )
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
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
                let expectedWeatherLabel = "Weather sea-level pressure, past week"
                let expectedWeatherValue = "From 29.80 to 30.12 inches of mercury. Most often 29.94 to 29.97 inches of mercury, 2 hours."
                let expectedBarometerLabel = "Phone barometer pressure, past week"
                let expectedBarometerValue = "From 29.51 to 29.52 inches of mercury. Most often 29.49 to 29.52 inches of mercury, 1 minute."
                var actualWeatherLabel: String?
                var actualWeatherValue: String?
                var actualBarometerLabel: String?
                var actualBarometerValue: String?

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
                        let weatherChart = try view.find(viewWithAccessibilityIdentifier: "weatherHistogram")
                        let barometerChart = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram")
                        actualWeatherLabel = try weatherChart.accessibilityLabel().string()
                        actualWeatherValue = try weatherChart.accessibilityValue().string()
                        actualBarometerLabel = try barometerChart.accessibilityLabel().string()
                        actualBarometerValue = try barometerChart.accessibilityValue().string()
                    }
                }

                #expect(actualWeatherLabel == expectedWeatherLabel)
                #expect(actualWeatherValue == expectedWeatherValue)
                #expect(actualBarometerLabel == expectedBarometerLabel)
                #expect(actualBarometerValue == expectedBarometerValue)
            }
        }
    }

    // Through the real store: three barometer readings in one hour 100 days ago, summed up by
    // compaction into one hour of three readings at their mean, 29.52 inHg.
    @Test func anHourTheHistorySummedUpCountsAsItsMinutesAtItsMean() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let hours: Double = ((now.timeIntervalSince1970 - 100 * 86_400) / 3_600).rounded(.down)
                let hourStart = Date(timeIntervalSince1970: hours * 3_600)
                let barometer = [29.50, 29.52, 29.54].enumerated().map { minute, pressure in
                    PressureReading(
                        pressure: Measurement(value: pressure, unit: .inchesOfMercury),
                        timestamp: hourStart + Double(minute) * 600,
                        source: .barometer
                    )
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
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
                try await Container.pressureHistoryStore().append(barometer).execute()
                _ = try await Container.pressureHistoryStore().compact(now: now).execute()
                let expectedLabel = "Phone barometer pressure, all time"
                let expected = "All at 29.52 inches of mercury, 3 minutes."
                var actual: String?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.all)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "histograms").accessibilityValue().string()) == "Hidden" {
                                try? view.find(viewWithAccessibilityIdentifier: "histograms").button().tap()
                            }
                            _ = try view.find(viewWithAccessibilityLabel: expectedLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "barometerHistogram").accessibilityValue().string()
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func aPeriodWithNoReadingsSaysSoForEachSource() async throws {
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
                let expectedWeather = "No weather data for this period yet."
                let expectedBarometer = "No barometer readings in this period. The app reads the barometer while it's open."
                var actualBarometer: String?
                var actualCharts: Int?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWeather) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualCharts = view.findAll(where: { (try? $0.accessibilityIdentifier().hasSuffix("Histogram")) == true }).count
                        try view.find(button: "Barometer").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualBarometer = try view.find(text: expectedBarometer).string()
                    }
                }

                #expect(actualBarometer == expectedBarometer)
                #expect(actualCharts == 0)
            }
        }
    }

    @Test(arguments: [PressureHistoryError.cannotOpenStore, .cannotFetch, .dataKeyUnavailable, .wrongDataKey])
    func aHistoryThatCannotBeReadSaysSoAndTheMigrainesStillShow(_ failure: PressureHistoryError) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let historyStore = MockPressureHistoryStore()
                given(historyStore).entries(in: .any).willProduce { _ in
                    DeferredTask<[PressureHistoryEntry]> { throw failure }.eraseToAnyUnitOfWork()
                }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.pressureHistoryStore.register { historyStore }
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
                let expected = "The pressure history can't be shown right now. Try again later."
                var actualDeleteButton: Bool?

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(sut) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(text: expected)
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualDeleteButton = (try? view.find(viewWithAccessibilityIdentifier: "deleteMigraine")) != nil
                    }
                }

                #expect(actualDeleteButton == true)
                verify(historyStore).entries(in: .any).called(.once)
            }
        }
    }

    @Test func theWeekIsChosenToStart() async throws {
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
                let expected = HistoryPeriod.week
                var actual: HistoryPeriod?

                let sut = HistoryView()
                try await ViewHosting.host(sut) {
                    try await sut.inspection.inspect { view in
                        actual = try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().selectedValue(HistoryPeriod.self)
                    }
                }

                #expect(actual == expected)
            }
        }
    }
}

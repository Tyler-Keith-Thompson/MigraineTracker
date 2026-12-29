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
// The one chart at a time, the header over it, the histograms behind their heading and the row that
// opens the log. The pressure history and the log are the real ones, in memory; the wall clock is a
// mock at Tuesday, December 15, 2026, 3:52 PM UTC, and the screen writes times in UTC for en_US. The
// list and the charts are read apart after the screen appears, so the test inspects until both show.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewSeriesTests {
    @Test func pickingAChartShowsItAloneAndMarksItsChipSelected() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                // Six hours of the weather, one reading an hour from 9:52 to 14:52, rising 1 hPa an
                // hour back in time, so 2:00 PM reads 1010 hPa, 3 hPa under 11:00 AM's; and the
                // barometer's last half hour, 15:22 to 15:51, at 1001 hPa. A migraine at 3:30 PM.
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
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
                let migraine = Date(timeIntervalSince1970: 1_797_348_600)
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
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
                try await Container.migraineLogStore().append(MigraineEntry(start: migraine)).execute()
                let expectedCondition = ConditionTimeline.Condition.relativeHumidity
                var actualBefore: [Int]?
                var actualAfter: [Int]?
                var actualCondition: ConditionTimeline.Condition?
                var actualSelected: [String]?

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityLabel: "Your log (1)")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualBefore = [view.findAll(PressureTimelinePanel.self).count, view.findAll(ConditionTimelinePanel.self).count]
                        try view.find(button: "Humidity").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualAfter = [view.findAll(PressureTimelinePanel.self).count, view.findAll(ConditionTimelinePanel.self).count]
                        actualCondition = try view.find(ConditionTimelinePanel.self).actualView().timeline.condition
                        actualSelected = try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "historySeries" })
                            .filter { try $0.accessibilityTraits().contains(.isSelected) }
                            .map { try $0.accessibilityLabel().string() }
                    }
                }

                #expect(actualBefore == [1, 0])
                #expect(actualAfter == [0, 1])
                #expect(actualCondition == expectedCondition)
                #expect(actualSelected == ["Humidity"])
            }
        }
    }

    @Test func thePickedChartStaysPickedWhenThePeriodChanges() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                // Six hours of the weather, one reading an hour from 9:52 to 14:52, rising 1 hPa an
                // hour back in time, so 2:00 PM reads 1010 hPa, 3 hPa under 11:00 AM's; and the
                // barometer's last half hour, 15:22 to 15:51, at 1001 hPa. A migraine at 3:30 PM.
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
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
                let migraine = Date(timeIntervalSince1970: 1_797_348_600)
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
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
                try await Container.migraineLogStore().append(MigraineEntry(start: migraine)).execute()
                let dayLabel = "Phone barometer pressure over time, past day"
                var actualSource: PressureSource?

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityLabel: "Your log (1)")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Barometer").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.day)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityLabel: dayLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualSource = try view.find(PressureTimelinePanel.self).actualView().timeline.source
                    }
                }

                #expect(actualSource == .barometer)
            }
        }
    }

    // Two entries: the row counts both, and the log it opens lists both, which History doesn't.
    @Test func theLogsRowCountsItsEntriesAndOpensThemOnAScreenOfTheirOwn() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                // Six hours of the weather, one reading an hour from 9:52 to 14:52, rising 1 hPa an
                // hour back in time, so 2:00 PM reads 1010 hPa, 3 hPa under 11:00 AM's; and the
                // barometer's last half hour, 15:22 to 15:51, at 1001 hPa. A migraine at 3:30 PM.
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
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
                let migraine = Date(timeIntervalSince1970: 1_797_348_600)
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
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
                try await Container.migraineLogStore().append(MigraineEntry(start: migraine)).execute()
                try await Container.migraineLogStore().append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_334_800))).execute()
                let expectedLabels = [
                    "Delete the migraine of Tuesday, December 15, 2026 at 3:30\u{202F}PM",
                    "Delete the migraine of Tuesday, December 15, 2026 at 11:40\u{202F}AM"
                ]
                var actualBefore: Int?
                var actualLabels: [String]?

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityLabel: "Your log (2)")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualBefore = view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" }).count
                        try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLabels = try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" })
                            .map { try $0.accessibilityLabel().string() }
                    }
                }

                #expect(actualBefore == 0)
                #expect(actualLabels == expectedLabels)
            }
        }
    }

    @Test func theHistogramsShowOnlyOnceTheirHeadingIsOpened() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                // Six hours of the weather, one reading an hour from 9:52 to 14:52, rising 1 hPa an
                // hour back in time, so 2:00 PM reads 1010 hPa, 3 hPa under 11:00 AM's; and the
                // barometer's last half hour, 15:22 to 15:51, at 1001 hPa. A migraine at 3:30 PM.
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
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
                let migraine = Date(timeIntervalSince1970: 1_797_348_600)
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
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
                try await Container.migraineLogStore().append(MigraineEntry(start: migraine)).execute()
                var actualClosed: Int?
                var actualOpen: Int?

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityLabel: "Your log (1)")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualClosed = view.findAll(PressureHistogramPanel.self).count
                        try view.find(viewWithAccessibilityIdentifier: "histograms").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualOpen = view.findAll(PressureHistogramPanel.self).count
                    }
                }

                #expect(actualClosed == 0)
                #expect(actualOpen == 2)
            }
        }
    }

    // While the finger drags, the header over the chart shows the moment and its value, and the callout
    // stays away, so nothing opens above the chart under the finger; lifting it shows the callout.
    @Test func theHeaderAndTheCalloutShowTheMomentUnderTheFingerAndTheCalloutsActionsWaitForItToLift() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                // Six hours of the weather, one reading an hour from 9:52 to 14:52, rising 1 hPa an
                // hour back in time, so 2:00 PM reads 1010 hPa, 3 hPa under 11:00 AM's; and the
                // barometer's last half hour, 15:22 to 15:51, at 1001 hPa. A migraine at 3:30 PM.
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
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
                let migraine = Date(timeIntervalSince1970: 1_797_348_600)
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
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
                try await Container.migraineLogStore().append(MigraineEntry(start: migraine)).execute()
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let expectedHeader = ["1010 hPa", "Dec 15, 2026, 2:00\u{2009}–\u{2009}3:00\u{202F}PM"]
                var actualHeader: [String]?
                var actualReadoutWhileDragging: Bool?
                var actualReadoutLifted: Bool?
                var actualCalloutWhileDragging: Bool?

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
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityLabel: "Your log (1)")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(PressureTimelinePanel.self).actualView().scrub(.drag(twoPM.addingTimeInterval(600)))
                    }
                    try await sut.inspection.inspect { view in
                        actualHeader = try ["chartHeaderValue", "chartHeaderTime"].map { identifier in
                            try view.find(viewWithAccessibilityIdentifier: identifier).text().string()
                        }
                        let callout = try view.find(MomentCallout.self)
                        actualReadoutWhileDragging = (try? callout.find(viewWithAccessibilityIdentifier: "addMigraine")) != nil
                        actualCalloutWhileDragging = (try? callout.find(text: "1010 hPa")) != nil
                        try view.find(PressureTimelinePanel.self).actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualReadoutLifted = (try? view.find(MomentCallout.self).find(viewWithAccessibilityIdentifier: "addMigraine")) != nil
                    }
                }

                #expect(actualHeader == expectedHeader)
                #expect(actualCalloutWhileDragging == true)
                #expect(actualReadoutWhileDragging == false)
                #expect(actualReadoutLifted == true)
            }
        }
    }
}

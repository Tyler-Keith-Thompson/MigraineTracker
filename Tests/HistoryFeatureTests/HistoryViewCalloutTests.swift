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

// The callout of the moment selected, over the chart: where it is, and what it offers.
//
// withMainSerialExecutor swaps a process-wide hook, which races when several test targets share a
// process. Bazel runs one process per target, and the main actor rules out a per-test
// QueueExecutor, so it stays.
//
// The pressure history and the log are the real ones, in memory. The wall clock is a mock at
// Tuesday, December 15, 2026, 3:52 PM UTC, and the screen writes times in UTC for en_US. A finger on
// a chart is what Swift Charts' selection would report, sent through the panel's own scrub; the
// callout is read back through its texts, in order. The list and the charts are read apart after
// the screen appears, so the test inspects until both show.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewCalloutTests {
    @Test func aHeldMomentShowsOneCalloutOverTheChartAndNoReadoutInTheScreensColumn() async throws {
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
                let expectedCallouts = 1
                let expectedInChart = true
                let expectedReadout = false
                var actualCallouts: Int?
                var actualInChart: Bool?
                var actualReadout: Bool?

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
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualCallouts = view.findAll(MomentCallout.self).count
                        actualInChart = (try? view.find(TimelineChart.self).find(MomentCallout.self)) != nil
                        // The one callout is the chart's: no card of the moment stands in the screen's
                        // column, above the chart or under it.
                        actualReadout = (try? view.find(viewWithAccessibilityIdentifier: "momentReadout")) != nil
                    }
                }

                #expect(actualCallouts == expectedCallouts)
                #expect(actualInChart == expectedInChart)
                #expect(actualReadout == expectedReadout)
            }
        }
    }

    @Test func theCalloutsAddAMigraineHereAddsItAndSaysSoOverTheChart() async throws {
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
                let expectedWords = "Migraine added at 2:00\u{202F}PM"
                var actualWords: String?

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
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(TimelineChart.self).find(MomentCallout.self).find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(TimelineChart.self).find(AddedMigraineCallout.self)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualWords = try view.find(TimelineChart.self).find(AddedMigraineCallout.self)
                            .find(viewWithAccessibilityIdentifier: "addedMigraine").text().string()
                    }
                }

                #expect(actualWords == expectedWords)
            }
        }
    }

    @Test func whileAFingerScrubsTheCalloutOffersNoActions() async throws {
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
                let expectedActions = [false, false, false]
                var actualActions: [Bool]?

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
                        try view.find(PressureTimelinePanel.self).actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                    }
                    try await sut.inspection.inspect { view in
                        let callout = try view.find(MomentCallout.self)
                        actualActions = ["addMigraine", "clearMoment", "allReadings"].map { identifier in
                            (try? callout.find(viewWithAccessibilityIdentifier: identifier)) != nil
                        }
                    }
                }

                #expect(actualActions == expectedActions)
            }
        }
    }

    // The panel opens under the chart, where a held callout that grows past the chart would cover
    // it; the rule stays at the moment, which the panel's start says.
    @Test func addingAMigraineHerePutsTheCalloutAwayThroughTheSaveAndUndoUntilAMomentIsPickedAgain() async throws {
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
                let addedWords = "Migraine added at 2:00\u{202F}PM"
                let expectedCallouts = [0, 0, 1]
                let expectedSelected: [Date?] = [twoPM, twoPM, twoPM]
                var actualCallouts: [Int] = []
                var actualSelected: [Date?] = []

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
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualCallouts.append(view.findAll(MomentCallout.self).count)
                        actualSelected.append(try view.find(PressureTimelinePanel.self).actualView().selected?.interval.start)
                    }
                    // Undo waits on the screen's test clock, which never moves, so it still shows.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: addedWords)
                            _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualCallouts.append(view.findAll(MomentCallout.self).count)
                        actualSelected.append(try view.find(PressureTimelinePanel.self).actualView().selected?.interval.start)
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(600)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualCallouts.append(view.findAll(MomentCallout.self).count)
                        actualSelected.append(try view.find(PressureTimelinePanel.self).actualView().selected?.interval.start)
                    }
                }

                #expect(actualCallouts == expectedCallouts)
                #expect(actualSelected == expectedSelected)
            }
        }
    }

    // VoiceOver hears the moment as the chart's value, so the callout's words are hidden from it,
    // and its buttons are elements of their own, for Voice Control and Full Keyboard Access too.
    @Test func aHeldCalloutsButtonsAreReachableAndItsWordsAreHiddenFromVoiceOver() async throws {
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
                let expectedLabels = ["Clear", "All readings", "Add a migraine here"]
                let expectedValues = ["Hidden", "Shown"]
                let expectedHidden = [true, true, true]
                var actualLabels: [String]?
                var actualValues: [String] = []
                var actualHidden: [Bool]?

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
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        let callout = try view.find(MomentCallout.self)
                        actualLabels = try ["clearMoment", "allReadings", "addMigraine"].map { identifier in
                            try callout.find(viewWithAccessibilityIdentifier: identifier).button().accessibilityLabel().string()
                        }
                        let allReadings = try callout.find(viewWithAccessibilityIdentifier: "allReadings").button()
                        actualValues.append(try allReadings.accessibilityValue().string())
                        try allReadings.tap()
                    }
                    try await sut.inspection.inspect { view in
                        let callout = try view.find(MomentCallout.self)
                        actualValues.append(try callout.find(viewWithAccessibilityIdentifier: "allReadings").button().accessibilityValue().string())
                        actualHidden = try ["momentTime", "allReadingsList"].map { identifier in
                            try callout.find(viewWithAccessibilityIdentifier: identifier).accessibilityHidden()
                        } + [try callout.find(text: "No migraine started").accessibilityHidden()]
                    }
                }

                #expect(actualLabels == expectedLabels)
                #expect(actualValues == expectedValues)
                #expect(actualHidden == expectedHidden)
            }
        }
    }
}

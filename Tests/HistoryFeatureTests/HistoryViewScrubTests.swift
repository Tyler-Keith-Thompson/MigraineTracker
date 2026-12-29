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
// The pressure history and the log are the real ones, in memory. The wall clock is a mock at
// Tuesday, December 15, 2026, 3:52 PM UTC, and the screen writes times in UTC for en_US. A finger on
// a chart is what Swift Charts' selection would report, sent through the panel's own scrub; the
// callout is read back through its texts, in order. The list and the charts are read apart after
// the screen appears, so the test inspects until both show.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewScrubTests {
    @Test func aSelectedMomentShowsItsTimeEachSourcesPressureAndItsChangeOrADash() async throws {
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
                // The weather's chart's own value first, then, behind "All readings", every other one, then its
                // buttons.
                let expected = [
                    "Dec 15, 2:00\u{2009}–\u{2009}3:00\u{202F}PM",
                    "1010 hPa", "-3.0 hPa in 3 h",
                    "No migraine started",
                    "Your phone's barometer", "No reading", "— in 3 h",
                    "Temperature", "No reading", "Humidity", "No reading", "Air quality", "No reading",
                    "All readings", "Add a migraine here"
                ]
                var actual: [String]?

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
                        try view.find(viewWithAccessibilityIdentifier: "allReadings").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actual = try view.find(MomentCallout.self).findAll(ViewType.Text.self).map { try $0.string() }
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func aMomentWithNoWeatherReadingSaysSoAndNamesTheMigraineThatStartedInIt() async throws {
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
                // The barometer's chart's own value first, then, behind "All readings", every other one, then its
                // buttons.
                let expected = [
                    "Dec 15, 3:00\u{2009}–\u{2009}4:00\u{202F}PM",
                    "1001 hPa", "— in 3 h",
                    "Migraine started at 3:30\u{202F}PM",
                    "Weather, sea level", "No reading", "— in 3 h",
                    "Temperature", "No reading", "Humidity", "No reading", "Air quality", "No reading",
                    "All readings", "Add a migraine here"
                ]
                var actual: [String]?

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
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .barometer })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(3_600 + 2_000)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "allReadings").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actual = try view.find(MomentCallout.self).findAll(ViewType.Text.self).map { try $0.string() }
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    @Test func pickingAnotherChartClearsTheMomentSelectedAndItsCallout() async throws {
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
                // Held on the barometer's chart, then gone once the weather's is picked: a new chart
                // starts with no moment, and its value is its summary again.
                let expectedStarts: [Date?] = [twoPM, nil]
                let expectedCallouts = [1, 0]
                let expectedValue = "From 1010 to 1015 hectopascals. 1 migraine marked."
                var actualStarts: [Date?]?
                var actualCallouts: [Int]?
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
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityLabel: "Your log (1)")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Barometer").tap()
                    }
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .barometer })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(59)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualStarts = [try view.find(PressureTimelinePanel.self).actualView().selected?.interval.start]
                        actualCallouts = [view.findAll(MomentCallout.self).count]
                        try view.find(button: "Pressure").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualStarts?.append(try view.find(PressureTimelinePanel.self).actualView().selected?.interval.start)
                        actualCallouts?.append(view.findAll(MomentCallout.self).count)
                        actualValue = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline").accessibilityValue().string()
                    }
                }

                #expect(actualStarts == expectedStarts)
                #expect(actualCallouts == expectedCallouts)
                #expect(actualValue == expectedValue)
            }
        }
    }

    @Test func withNoMomentSelectedNoCalloutShowsAndTheHeaderShowsTheNewestReading() async throws {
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
                let expectedHeader = ["1010 hPa", "Latest: Dec 15, 2026, 2:00\u{2009}–\u{2009}3:00\u{202F}PM"]
                let expectedValue = "From 1010 to 1015 hectopascals. 1 migraine marked."
                var actualReadout: Bool?
                var actualHeader: [String]?
                var actualValue: String?
                var actualMarks: [Bool]?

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
                        actualReadout = (try? view.find(MomentCallout.self)) != nil
                        actualHeader = try ["chartHeaderValue", "chartHeaderTime"].map { identifier in
                            try view.find(viewWithAccessibilityIdentifier: identifier).text().string()
                        }
                        actualValue = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline").accessibilityValue().string()
                        actualMarks = try view.findAll(PressureTimelinePanel.self).map { try $0.actualView().selected == nil }
                    }
                }

                #expect(actualReadout == false)
                #expect(actualHeader == expectedHeader)
                #expect(actualValue == expectedValue)
                #expect(actualMarks == [true])
            }
        }
    }

    // The pulse is the value the chart's sensoryFeedback watches: each change plays one haptic.
    @Test func theFeedbackPulseChangesOnANewMomentAndOnAMigrainesAndNotOtherwise() async throws {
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
                let elevenAM = twoPM.addingTimeInterval(-3 * 3_600)
                let expectedCounts = [0, 1, 1, 1, 2, 3, 3, 3]
                let expectedFeedback: [PressureMoment.Feedback?] = [nil, .selection, .selection, .selection, .selection, .impact, .impact, .impact]
                var pulses: [TimelineScrub.Pulse] = []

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
                        pulses.append(try view.find(PressureTimelinePanel.self).actualView().pulse)
                    }
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(600)))
                    }
                    try await sut.inspection.inspect { view in
                        pulses.append(try view.find(PressureTimelinePanel.self).actualView().pulse)
                    }
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(3_000)))
                    }
                    try await sut.inspection.inspect { view in
                        pulses.append(try view.find(PressureTimelinePanel.self).actualView().pulse)
                    }
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        pulses.append(try view.find(PressureTimelinePanel.self).actualView().pulse)
                    }
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(elevenAM))
                    }
                    try await sut.inspection.inspect { view in
                        pulses.append(try view.find(PressureTimelinePanel.self).actualView().pulse)
                    }
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(3_600 + 60)))
                    }
                    try await sut.inspection.inspect { view in
                        pulses.append(try view.find(PressureTimelinePanel.self).actualView().pulse)
                    }
                    try await sut.inspection.inspect { view in
                        // What the chart's adjustable action calls: ViewInspector can't call one on iOS 16 or later.
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().adjust(.decrement)
                    }
                    try await sut.inspection.inspect { view in
                        pulses.append(try view.find(PressureTimelinePanel.self).actualView().pulse)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "clearMoment").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        pulses.append(try view.find(PressureTimelinePanel.self).actualView().pulse)
                    }
                }

                #expect(pulses.map(\.count) == expectedCounts)
                #expect(pulses.map(\.feedback) == expectedFeedback)
            }
        }
    }

    @Test func liftingTheFingerHoldsTheMomentInTheCalloutUntilItsClearIsTapped() async throws {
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
                let expectedHeld = twoPM
                let expectedHeldTitle = "Dec 15, 2:00\u{2009}–\u{2009}3:00\u{202F}PM"
                var actualHeld: Date?
                var actualHeldTitle: String?
                var actualClearedTitle: String?
                var actualCleared: [Date?]?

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
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(600)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualHeld = try view.find(PressureTimelinePanel.self).actualView().selected?.interval.start
                        let callout = try view.find(TimelineChart.self).find(MomentCallout.self)
                        actualHeldTitle = try callout.find(viewWithAccessibilityIdentifier: "momentTime").text().string()
                        try callout.find(viewWithAccessibilityIdentifier: "clearMoment").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualClearedTitle = try? view.find(MomentCallout.self).find(viewWithAccessibilityIdentifier: "momentTime").text().string()
                        actualCleared = try view.findAll(PressureTimelinePanel.self).map { try $0.actualView().selected?.interval.start }
                    }
                }

                #expect(actualHeld == expectedHeld)
                #expect(actualHeldTitle == expectedHeldTitle)
                #expect(actualClearedTitle == nil)
                #expect(actualCleared == [nil])
            }
        }
    }

    @Test func clearingAHeldMomentKeepsEveryPainMarkDrawn() async throws {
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
                let expectedMarks = [migraine]
                var actualHeldMarks: [Date]?
                var actualClearedMarks: [Date]?
                var actualCleared: Date?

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
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(600)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualHeldMarks = try view.find(TimelineChart.self).actualView().marks.marked.map(\.start)
                        try view.find(TimelineChart.self).find(MomentCallout.self).find(viewWithAccessibilityIdentifier: "clearMoment").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(TimelineChart.self).actualView()
                        actualCleared = chart.selected?.interval.start
                        actualClearedMarks = chart.marks.marked.map(\.start)
                    }
                }

                #expect(actualHeldMarks == expectedMarks)
                #expect(actualCleared == nil)
                #expect(actualClearedMarks == expectedMarks)
            }
        }
    }

    @Test func changingThePeriodClearsTheSelectedMoment() async throws {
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
                let expectedBefore = "Dec 15, 2:00\u{2009}–\u{2009}3:00\u{202F}PM"
                let dayLabel = "Weather sea-level pressure over time, past day"
                var actualBefore: String?
                var actualAfter: String?
                var actualSelected: [Date?]?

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
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualBefore = try view.find(MomentCallout.self).find(viewWithAccessibilityIdentifier: "momentTime").text().string()
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.day)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityLabel: dayLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualAfter = try? view.find(MomentCallout.self).find(viewWithAccessibilityIdentifier: "momentTime").text().string()
                        actualSelected = try view.findAll(PressureTimelinePanel.self).map { try $0.actualView().selected?.interval.start }
                    }
                }

                #expect(actualBefore == expectedBefore)
                #expect(actualAfter == nil)
                #expect(actualSelected == [nil])
            }
        }
    }

    @Test func voiceOverStepsTheSelectionAMomentAtATimeAndHearsIt() async throws {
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
                let nineAM = twoPM.addingTimeInterval(-5 * 3_600)
                let expectedFirst = "December 15, 2026, 9:00\u{2009}–\u{2009}10:00\u{202F}AM. Weather sea-level pressure 1015 hectopascals, "
                    + "not enough readings for a change over 3 hours. Phone barometer pressure, no reading. "
                    + "Temperature, no reading. Relative humidity, no reading. US Air Quality Index, no reading. No migraine started."
                let expectedStarts = [nineAM, nineAM + 3_600, nineAM]
                var actualStarts: [Date?] = []
                var actualFirst: String?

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
                    for direction in [AccessibilityAdjustmentDirection.increment, .increment, .decrement] {
                        try await sut.inspection.inspect { view in
                            try view.find(button: "Barometer").tap()
                        }
                        try await sut.inspection.inspect { view in
                            // What the chart's adjustable action calls: ViewInspector can't call one on iOS 16 or later.
                            let panels = view.findAll(PressureTimelinePanel.self)
                            let panel = try #require(try panels.first { try $0.actualView().timeline.source == .barometer })
                            try panel.actualView().adjust(direction)
                        }
                        try await sut.inspection.inspect { view in
                            actualStarts.append(try view.find(PressureTimelinePanel.self).actualView().selected?.interval.start)
                            if actualFirst == nil {
                                actualFirst = try view.find(viewWithAccessibilityIdentifier: "barometerTimeline").accessibilityValue().string()
                            }
                        }
                    }
                }

                #expect(actualStarts == expectedStarts)
                #expect(actualFirst == expectedFirst)
            }
        }
    }
}

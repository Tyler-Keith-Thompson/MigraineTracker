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

// The buttons that pick which kinds the history shows, and the key under the charts. The log and
// the pressure history are the real ones, in memory, holding six hours of the weather's pressure
// (so the moments are hours) and the barometer's last half hour; the clock is a mock at Tuesday,
// December 15, 2026, 3:52 PM UTC. See HistoryViewTests.swift for withMainSerialExecutor and the
// waits.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewPainKindFilterTests {
    @Test(arguments: [PainKind.migraine, .headache])
    func aLogOfOneKindHasNoFilter(kind: PainKind) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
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
                Container.migraineLogStore.useProduction()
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
                for start in [now - 3_600, now - 7_200] {
                    try await Container.migraineLogStore().append(MigraineEntry(start: start, kind: kind)).execute()
                }
                let expected = 0
                var actual: Int?

                let sut = HistoryView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actual = view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "painKindFilter" }).count
                    }
                }

                #expect(actual == expected)
            }
        }
    }

    // A person who logs only migraines sees the screen as it was before other kinds: the plain
    // dashed lines, no key, no symbol beside a row, and the words about migraines.
    @Test func aLogOfMigrainesAloneShowsNoKeyNoSymbolAndTheMigrainesWords() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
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
                Container.migraineLogStore.useProduction()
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
                try await Container.migraineLogStore().append(MigraineEntry(start: now - 3_600)).execute()
                let expectedValue = "From 1010 to 1015 hectopascals. 1 migraine marked."
                let expectedCaption = "Pressure in hPa. Dashed lines: migraines"
                var actualKey: Bool?
                var actualSymbols: Int?
                var actualToggle: Bool?
                var actualCaption: Bool?

                let sut = HistoryView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find { chart in
                                try chart.accessibilityIdentifier() == "weatherTimeline" && chart.accessibilityValue().string() == expectedValue
                            }
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualKey = (try? view.find(viewWithAccessibilityIdentifier: "painMarkLegend")) != nil
                        actualSymbols = view.findAll(PainMarkSymbol.self).count
                        actualToggle = (try? view.find(button: "Hide migraines")) != nil
                        actualCaption = (try? view.find(text: expectedCaption)) != nil
                    }
                }

                #expect(actualKey == false)
                #expect(actualSymbols == 0)
                #expect(actualToggle == true)
                #expect(actualCaption == true)
            }
        }
    }

    @Test func pickingAKindShowsOnlyItsMarksRowsAndCalloutAndAllKindsShowsEveryKindAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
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
                // A migraine at 3:10 PM and a headache at 3:30 PM, in the hour the drag selects, and
                // joint pain the day before.
                let entries = [
                    MigraineEntry(start: Date(timeIntervalSince1970: 1_797_347_400)),
                    MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600), kind: .headache),
                    MigraineEntry(start: Date(timeIntervalSince1970: 1_797_263_520), kind: .jointPain(.knees))
                ]
                for entry in entries {
                    try await Container.migraineLogStore().append(entry).execute()
                }
                let threePM = Date(timeIntervalSince1970: 1_797_346_800)
                let expectedButtons = ["All kinds", "Migraine", "Headache", "Joint pain"]
                let expectedSelectedAtFirst = ["All kinds"]
                let expectedEveryKind: Set<PainKind> = [.migraine, .headache, .jointPain(.knees)]
                let expectedHeadacheMarks: [[PainKind]] = [[.headache]]
                let expectedHeadacheRows = ["Delete the headache of Tuesday, December 15, 2026 at 3:30\u{202F}PM"]
                let expectedReadoutOfEvery = ["1 migraine started", "1 headache started"]
                let expectedReadoutOfHeadache = "Headache started at 3:30\u{202F}PM"
                let expectedKey = ["Key to the marks", "Migraine", "Headache", "Joint pain"]
                var actualButtons: [String]?
                var actualSelectedAtFirst: [String]?
                var actualReadoutOfEvery: [String]?
                var actualKey: [String]?
                var actualHeadacheMarks: [[PainKind]]?
                var actualHeadacheRows: [String]?
                var actualReadoutOfHeadache: [String]?
                var actualHeadacheSelected: Bool?
                var actualMarksAgain: [Set<PainKind>]?
                var actualRowsAgain: Int?

                let sut = HistoryView()
                let inspection = sut.inspection
                let hosted = sut
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(hosted) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "painKindFilter")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Barometer").tap()
                    }
                    try await sut.inspection.inspect { view in
                        let buttons = view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "painKindFilter" })
                        actualButtons = try buttons.map { try $0.accessibilityLabel().string() }
                        actualSelectedAtFirst = try buttons
                            .filter { try $0.accessibilityTraits().contains(.isSelected) }
                            .map { try $0.accessibilityLabel().string() }
                        let key = try view.find(viewWithAccessibilityIdentifier: "painMarkLegend")
                        actualKey = try key.findAll(ViewType.Text.self).map { try $0.string() }
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(try panels.first { try $0.actualView().timeline.source == .barometer })
                        try panel.actualView().scrub(.drag(threePM.addingTimeInterval(2_000)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        let started = try view.find(viewWithAccessibilityIdentifier: "momentStarted")
                        actualReadoutOfEvery = try started.findAll(ViewType.Text.self).map { try $0.string() }
                        try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                        try view.find(button: "Headache").tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualHeadacheMarks = try view.findAll(PressureTimelinePanel.self).map { try $0.actualView().marks.marked.map(\.kind) }
                        actualHeadacheRows = try view
                            .findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" })
                            .map { try $0.accessibilityLabel().string() }
                        actualReadoutOfHeadache = try view.find(MomentCallout.self).findAll(ViewType.Text.self).map { try $0.string() }
                        actualHeadacheSelected = try view.find(button: "Headache").accessibilityTraits().contains(.isSelected)
                        try view.find(button: "All kinds").tap()
                    }
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        actualMarksAgain = try panels.map { try Set($0.actualView().marks.marked.map(\.kind)) }
                        actualRowsAgain = view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" }).count
                    }
                }

                #expect(actualButtons == expectedButtons)
                #expect(actualSelectedAtFirst == expectedSelectedAtFirst)
                #expect(actualKey == expectedKey)
                #expect(actualReadoutOfEvery == expectedReadoutOfEvery)
                #expect(actualHeadacheMarks == expectedHeadacheMarks)
                #expect(actualHeadacheRows == expectedHeadacheRows)
                #expect(actualReadoutOfHeadache?.contains(expectedReadoutOfHeadache) == true)
                #expect(actualHeadacheSelected == true)
                #expect(actualMarksAgain == [expectedEveryKind])
                #expect(actualRowsAgain == entries.count)
            }
        }
    }

    @Test func theKindPickedStaysWhenAnotherPeriodIsPicked() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
                        timestamp: now.addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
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
                Container.migraineLogStore.useProduction()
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
                // Back pain ten days ago, in the month but not the week.
                let entries = [
                    MigraineEntry(start: now - 3_600),
                    MigraineEntry(start: now - 10 * 86_400, kind: .backPain),
                    MigraineEntry(start: now - 2 * 3_600, kind: .backPain)
                ]
                for entry in entries {
                    try await Container.migraineLogStore().append(entry).execute()
                }
                let expectedMarks: [[Date]] = [[now - 2 * 3_600, now - 10 * 86_400]]
                let expectedRows = 2
                var actualMarks: [[Date]]?
                var actualRows: Int?
                var actualSelected: Bool?

                let sut = HistoryView()
                let inspection = sut.inspection
                try await ViewHosting.host(sut.environment(\.locale, Locale(identifier: "en_US"))) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                            _ = try view.find(viewWithAccessibilityIdentifier: "painKindFilter")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Back pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "historyPeriod").picker().select(value: HistoryPeriod.month)
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            let panel = try view.find(PressureTimelinePanel.self)
                            guard try panel.actualView().period == .month else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualMarks = try view.findAll(PressureTimelinePanel.self).map { try $0.actualView().marks.marked.map(\.start) }
                        actualRows = view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" }).count
                        actualSelected = try view.find(button: "Back pain").accessibilityTraits().contains(.isSelected)
                    }
                }

                #expect(actualMarks == expectedMarks)
                #expect(actualRows == expectedRows)
                #expect(actualSelected == true)
            }
        }
    }
}

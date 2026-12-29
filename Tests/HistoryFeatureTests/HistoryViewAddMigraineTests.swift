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
import Synchronization
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// See HistoryViewTests.swift for withMainSerialExecutor.
//
// The pressure history is the real one, in memory: six hours of the weather, one reading an hour
// from 9:52 AM to 2:52 PM UTC on Tuesday, December 15, 2026, and the barometer's last half hour, so
// each moment is an hour. The migraine log is a mock over a list the test holds, with one migraine
// at 3:30 PM, and Health a mock whose writes open a gate, since nothing waits for them. The wall
// clock is a mock at 3:52 PM; Undo's time is a TestClock the test advances once the screen sleeps
// on it. A finger on a chart is what Swift Charts' selection would report, sent through the line's
// own scrub. "Add a migraine here" adds it at once; the callout that says so, and the sheet that
// moves its start, write in the screen's locale and time zone, en_US and UTC.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewAddMigraineTests {
    @Test func addingAMigraineAtAnHourKeepsItAtTheHoursStartAndListsAndMarksItAtOnce() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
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
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let expectedWords = "Migraine added at 2:00\u{202F}PM"
                let expectedDeleteLabel = "Delete the migraine of Tuesday, December 15, 2026 at 2:00\u{202F}PM"
                let expectedMarks = [twoPM, Date(timeIntervalSince1970: 1_797_348_600)]
                var actualMarks: [[Date]?]?
                var actualCalloutWords: String?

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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(text: expectedWords)
                            _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == expectedDeleteLabel })
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualMarks = try view.findAll(PressureTimelinePanel.self).map { try $0.actualView().marks.entries?.map(\.start).sorted() }
                        actualCalloutWords = try view.find(TimelineChart.self).find(AddedMigraineCallout.self)
                            .find(viewWithAccessibilityIdentifier: "addedMigraine").text().string()
                    }
                }

                #expect(actualMarks == [expectedMarks])
                #expect(actualCalloutWords == expectedWords)
                verify(migraineLog).append(.matching { $0.start == twoPM }).called(.once)
            }
        }
    }

    @Test func theTimeSheetReachesFromThePeriodsStartToNowAlone() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .updateStart(of: .any, to: .any).willProduce { entry, start in
                        DeferredTask {
                            logged.withLock { entries in
                                entries = entries.map { $0.id == entry.id ? $0.replacingStart(with: start) : $0 }.sorted { $0.start < $1.start }
                            }
                        }
                        .eraseToAnyUnitOfWork()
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
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                // The screen opens on the week up to now, 3:52 PM.
                let expectedRange = now.addingTimeInterval(-7 * 86_400) ... now
                var actualRange: ClosedRange<Date>?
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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "changeAddedMigraineTime")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "changeAddedMigraineTime").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualRange = try view.find(MigraineStartSheet.self).actualView().range
                    }
                }

                #expect(actualRange == expectedRange)
            }
        }
    }

    // The sheet's wheel is a DatePicker, which ViewInspector can set through its binding.
    @Test func changingTheTimeMovesTheMigraineJustAddedAndNamesOneLoggedWithinAnHour() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .updateStart(of: .any, to: .any).willProduce { entry, start in
                        DeferredTask {
                            logged.withLock { entries in
                                entries = entries.map { $0.id == entry.id ? $0.replacingStart(with: start) : $0 }.sorted { $0.start < $1.start }
                            }
                        }
                        .eraseToAnyUnitOfWork()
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
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let picked = twoPM.addingTimeInterval(45 * 60)
                let expectedNearbyBefore = false
                let expectedNearby = "You logged one at 3:30\u{202F}PM."
                let expectedWords = "Migraine added at 2:45\u{202F}PM"
                var actualNearbyBefore: Bool?
                var actualNearby: String?
                var actualMarks: [Date]?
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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "changeAddedMigraineTime")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualNearbyBefore = (try? view.find(viewWithAccessibilityIdentifier: "nearbyMigraine")) != nil
                        try view.find(viewWithAccessibilityIdentifier: "changeAddedMigraineTime").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker().select(date: picked)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: expectedWords)
                            _ = try view.find(viewWithAccessibilityIdentifier: "nearbyMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualNearby = try view.find(viewWithAccessibilityIdentifier: "nearbyMigraine").text().string()
                        actualMarks = try view.find(TimelineChart.self).actualView().marks.marked.map(\.start).sorted()
                    }
                }

                #expect(actualNearbyBefore == expectedNearbyBefore)
                #expect(actualNearby == expectedNearby)
                #expect(actualMarks == [picked, Date(timeIntervalSince1970: 1_797_348_600)])
                verify(migraineLog).append(.matching { $0.start == twoPM }).called(.once)
                verify(migraineLog).updateStart(of: .matching { $0.start == twoPM }, to: .value(picked)).called(.once)
                verify(announcements).announce(.value(expectedWords)).called(.once)
            }
        }
    }

    @Test func aTimeTheLogCantSaveLeavesTheMigraineJustAddedWhereItWasAndSaysSoToVoiceOverToo() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .updateStart(of: .any, to: .any).willProduce { _, _ in
                        DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork()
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
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let picked = twoPM.addingTimeInterval(45 * 60)
                let expectedWords = "Migraine added at 2:00\u{202F}PM"
                let expectedFailure = "That time wasn't saved. Try again."
                var actualWords: String?
                var actualMarks: [Date]?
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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "changeAddedMigraineTime")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "changeAddedMigraineTime").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker().select(date: picked)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: expectedFailure)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualWords = try view.find(text: expectedWords).string()
                        actualMarks = try view.find(TimelineChart.self).actualView().marks.marked.map(\.start).sorted()
                    }
                }

                #expect(actualWords == expectedWords)
                #expect(actualMarks == [twoPM, Date(timeIntervalSince1970: 1_797_348_600)])
                verify(migraineLog).append(.matching { $0.start == twoPM }).called(.once)
                verify(migraineLog).updateStart(of: .matching { $0.start == twoPM }, to: .value(picked)).called(.once)
                verify(announcements).announce(.value(expectedFailure)).called(.once)
            }
        }
    }

    @Test func cancellingTheTimeSheetLeavesTheMigraineJustAddedWhereItWas() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .updateStart(of: .any, to: .any).willProduce { entry, start in
                        DeferredTask {
                            logged.withLock { entries in
                                entries = entries.map { $0.id == entry.id ? $0.replacingStart(with: start) : $0 }.sorted { $0.start < $1.start }
                            }
                        }
                        .eraseToAnyUnitOfWork()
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
                try await Container.pressureHistoryStore().append(weather + barometer).execute()
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let expectedWords = "Migraine added at 2:00\u{202F}PM"
                var actualSheetAfter: Bool?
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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM.addingTimeInterval(1_200)))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "changeAddedMigraineTime")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "changeAddedMigraineTime").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker()
                            .select(date: twoPM.addingTimeInterval(45 * 60))
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "cancelMigraineStart").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualSheetAfter = (try? view.find(viewWithAccessibilityIdentifier: "migraineStartPicker")) != nil
                        actualWords = try view.find(viewWithAccessibilityIdentifier: "addedMigraine").text().string()
                    }
                }

                #expect(actualSheetAfter == false)
                #expect(actualWords == expectedWords)
                verify(migraineLog).updateStart(of: .any, to: .any).called(.never)
            }
        }
    }
    // VoiceOver steps to a moment on a line, where a custom action opens the same panel.
    @Test func theLinesVoiceOverActionAddsAMigraineAtTheSelectedMoment() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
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
                try await Container.pressureHistoryStore().append(weather).execute()
                // The first moment, 9:00 AM, which the reading at 9:52 AM stands in: a step forward
                // from nothing selected lands on it.
                let expectedWords = "Migraine added at 9:00\u{202F}AM"
                var actualActionBefore: Bool?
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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let chart = try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                        actualActionBefore = (try? chart.accessibilityActions().find(button: "Add a migraine here")) != nil
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        // What the chart's adjustable action calls: ViewInspector can't call one on iOS 16 or later.
                        try panel.actualView().adjust(.increment)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "weatherTimeline")
                            .accessibilityActions().find(button: "Add a migraine here").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualWords = try view.find(viewWithAccessibilityIdentifier: "addedMigraine").text().string()
                    }
                }

                #expect(actualActionBefore == false)
                #expect(actualWords == expectedWords)
            }
        }
    }

    @Test func undoRemovesTheMigraineJustAddedFromTheLogAndFromHealthAndSaysSo() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0.removeAll { $0.id == entry.id } } }.eraseToAnyUnitOfWork()
                    }
                let deleted = SingleValueSubject<MigraineEntry>()
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                given(healthService).delete(.any).willProduce { entry in
                    DeferredTask { try? deleted.send(entry) }.eraseToAnyUnitOfWork()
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
                Container.migraineLogStore.register { migraineLog }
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
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let addedWords = "Migraine added at 2:00\u{202F}PM"
                let expectedWords = "Migraine removed"
                let expectedLabels = ["Delete the migraine of Tuesday, December 15, 2026 at 3:30\u{202F}PM"]
                var actualUndoAfter: Bool?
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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: addedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(text: expectedWords)
                            if view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" }).count != 1 {
                                throw InspectionError.notSupported("The list hasn't been read again yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualUndoAfter = (try? view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")) != nil
                        actualLabels = try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" })
                            .map { try $0.accessibilityLabel().string() }
                    }
                }
                let actualDeleted = try await deleted.execute()

                #expect(actualUndoAfter == false)
                #expect(actualLabels == expectedLabels)
                #expect(actualDeleted.start == twoPM)
                verify(migraineLog).remove(.matching { $0.start == twoPM }).called(.once)
                verify(healthService).save(.any).called(.never)
            }
        }
    }

    @Test func aMigraineAddedGoesToHealthOnceUndosTenSecondsRunOutAndUndoGoes() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                // The person has been asked, so the screen showing first copies the 3:30 PM migraine
                // already logged, which the test waits for before adding another.
                let caughtUp = SingleValueSubject<Void>()
                let saved = SingleValueSubject<MigraineEntry>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            if entry.start == twoPM {
                                try? saved.send(entry)
                            } else {
                                try? caughtUp.send()
                            }
                        }.eraseToAnyUnitOfWork()
                    }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.register { migraineLog }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(undoClock) }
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
                let words = "Migraine added at 2:00\u{202F}PM"
                var actualUndoAtNineSeconds: Bool?
                var actualSleepingAtNineSeconds: Bool?
                var actualUndoAfter: Bool?
                var actualWordsAfter: Bool?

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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: caughtUp.isCompleted, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: words)
                            _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: .seconds(9))
                    // Undo's wait still sleeping is what keeps it showing, rather than the screen not
                    // having caught up with its end yet.
                    actualSleepingAtNineSeconds = (try? await undoClock.checkSuspension()) == nil
                    try await sut.inspection.inspect { view in
                        actualUndoAtNineSeconds = (try? view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")) != nil
                    }
                    await undoClock.advance(by: .seconds(1))
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")) != nil {
                                throw InspectionError.notSupported("Undo still shows")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualUndoAfter = (try? view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")) != nil
                        actualWordsAfter = (try? view.find(text: words)) != nil
                    }
                }
                let actualSaved = try await saved.execute()

                #expect(actualSleepingAtNineSeconds == true)
                #expect(actualUndoAtNineSeconds == true)
                #expect(actualUndoAfter == false)
                #expect(actualWordsAfter == true)
                #expect(actualSaved.start == twoPM)
                verify(healthService).save(.matching { $0.start == twoPM }).called(.once)
            }
        }
    }

    @Test func aMigraineTheLogCantSaveIsntListedOrSentToHealthAndTheScreenSaysSo() async throws {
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
                let logged = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [logged] }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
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
                Container.migraineLogStore.register { migraineLog }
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
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                try await Container.pressureHistoryStore().append(weather).execute()
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let expectedWords = "That migraine wasn't saved. Try again."
                let expectedLabels = ["Delete the migraine of Tuesday, December 15, 2026 at 3:30\u{202F}PM"]
                var actualUndo: Bool?
                var actualLabels: [String]?
                var actualAddAgain: Bool?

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
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    // The add put the callout away; a tap on the moment brings it back.
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        actualUndo = (try? view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")) != nil
                        actualAddAgain = try !view.find(viewWithAccessibilityIdentifier: "addMigraine").button().isDisabled()
                        // Only now, as over the callout the log leaves the words to the app's card.
                        try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualLabels = try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" })
                            .map { try $0.accessibilityLabel().string() }
                    }
                }
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }

                #expect(actualUndo == false)
                #expect(actualLabels == expectedLabels)
                #expect(actualAddAgain == true)
                verify(migraineLog).append(.matching { $0.start == twoPM }).called(.once)
                verify(healthService).save(.any).called(.never)
                verify(announcements).announce(.value(expectedWords)).called(.once)
            }
        }
    }

    @Test func anUndoTheLogCantDoSaysTheMigraineCanBeDeletedInTheListAndKeepsItListed() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
                // Not asked yet, so the screen showing writes nothing to Health.
                let healthService = MockHealthService()
                given(healthService).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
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
                Container.migraineLogStore.register { migraineLog }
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
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let addedWords = "Migraine added at 2:00\u{202F}PM"
                let expectedWords = "That migraine wasn't removed. You can delete it in your log."
                let expectedLabels = [
                    "Delete the migraine of Tuesday, December 15, 2026 at 3:30\u{202F}PM",
                    "Delete the migraine of Tuesday, December 15, 2026 at 2:00\u{202F}PM"
                ]
                var actualUndoAfter: Bool?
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
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: addedWords)
                            _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualUndoAfter = (try? view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")) != nil
                        // Only now, as over the callout the log leaves the words to the app's card.
                        try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualLabels = try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" })
                            .map { try $0.accessibilityLabel().string() }
                    }
                }
                // A removal from Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }

                #expect(actualUndoAfter == false)
                #expect(actualLabels == expectedLabels)
                verify(migraineLog).remove(.matching { $0.start == twoPM }).called(.once)
                verify(healthService).delete(.any).called(.never)
            }
        }
    }

    // The 2:00 PM migraine's Undo is taken away by the 1:00 PM one added after it, so the first goes
    // to Health at once, without its ten seconds running out.
    @Test func aSecondMigraineAddedWhileUndoShowsSendsTheFirstToHealthAtOnce() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let onePM = Date(timeIntervalSince1970: 1_797_339_600)
                // The person has been asked, so the screen showing first copies the 3:30 PM migraine
                // already logged, which the test waits for before adding another.
                let caughtUp = SingleValueSubject<Void>()
                let saved = SingleValueSubject<MigraineEntry>()
                let saves = Mutex<[Date]>([])
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            saves.withLock { $0.append(entry.start) }
                            if entry.start == twoPM {
                                try? saved.send(entry)
                            } else {
                                try? caughtUp.send()
                            }
                        }.eraseToAnyUnitOfWork()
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
                Container.migraineLogStore.register { migraineLog }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                // Never advanced, so no Undo's time runs out.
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
                let firstWords = "Migraine added at 2:00\u{202F}PM"
                let secondWords = "Migraine added at 1:00\u{202F}PM"
                var actualFirstWordsAfter: Bool?
                var actualUndoAfter: Bool?
                var actualSecondSavedWhileShown: Bool?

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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: caughtUp.isCompleted, timeout: .seconds(5))
                    for start in [twoPM, onePM] {
                        try await sut.inspection.inspect { view in
                            let panels = view.findAll(PressureTimelinePanel.self)
                            let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                            try panel.actualView().scrub(.drag(start))
                            try panel.actualView().scrub(.lift)
                        }
                        try await sut.inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                        }
                        try await wait(
                            until: (try? await inspection.inspect { view in
                                _ = try view.find(text: start == twoPM ? firstWords : secondWords)
                                _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                            }) != nil,
                            timeout: .seconds(5)
                        )
                    }
                    try await sut.inspection.inspect { view in
                        actualFirstWordsAfter = (try? view.find(text: firstWords)) != nil
                        actualUndoAfter = (try? view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")) != nil
                    }
                    // A save asked for before this job would have run by the time it does.
                    try await Container.healthWriteQueue().enqueue { }
                    actualSecondSavedWhileShown = saves.withLock { $0 }.contains(onePM)
                }
                let actualSaved = try await saved.execute()
                try await Container.healthWriteQueue().enqueue { }

                #expect(actualFirstWordsAfter == false)
                #expect(actualUndoAfter == true)
                #expect(actualSaved.start == twoPM)
                #expect(actualSecondSavedWhileShown == false)
                verify(healthService).save(.matching { $0.start == twoPM }).called(.once)
            }
        }
    }

    @Test func deletingTheMigraineJustAddedWhileUndoShowsTakesUndoAwayAndNeverSendsItToHealth() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0.removeAll { $0.id == entry.id } } }.eraseToAnyUnitOfWork()
                    }
                // The person has been asked, so the screen showing first copies the 3:30 PM migraine
                // already logged, which the test waits for before adding another.
                let caughtUp = SingleValueSubject<Void>()
                let deleted = SingleValueSubject<MigraineEntry>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { try? caughtUp.send() }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { entry in DeferredTask { try? deleted.send(entry) }.eraseToAnyUnitOfWork() }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.register { migraineLog }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(undoClock) }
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
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let words = "Migraine added at 2:00\u{202F}PM"
                let label = "Delete the migraine of Tuesday, December 15, 2026 at 2:00\u{202F}PM"
                let expectedLabels = ["Delete the migraine of Tuesday, December 15, 2026 at 3:30\u{202F}PM"]
                var actualWordsAfter: Bool?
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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: caughtUp.isCompleted, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                            _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == label })
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == label }).tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            if (try? view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")) != nil {
                                throw InspectionError.notSupported("Undo still shows")
                            }
                            if view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" }).count != 1 {
                                throw InspectionError.notSupported("The list hasn't been read again yet")
                            }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    // Undo's ten seconds would have run out by now, had the deletion left them running.
                    await undoClock.advance(by: .seconds(10))
                    try await sut.inspection.inspect { view in
                        actualWordsAfter = (try? view.find(text: words)) != nil
                        actualLabels = try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" })
                            .map { try $0.accessibilityLabel().string() }
                    }
                }
                let actualDeleted = try await deleted.execute()
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }

                #expect(actualWordsAfter == false)
                #expect(actualLabels == expectedLabels)
                #expect(actualDeleted.start == twoPM)
                verify(migraineLog).remove(.matching { $0.start == twoPM }).called(.once)
                verify(healthService).save(.matching { $0.start == twoPM }).called(.never)
            }
        }
    }

    // Delete takes Undo away from the migraine just added, so one the log then can't delete is kept,
    // listed, and copied to Health at once, never twice, rather than left for a catch-up.
    @Test func aMigraineJustAddedThatTheLogCantDeleteIsKeptAndSentToHealthOnce() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                // The person has been asked, so the screen showing first copies the 3:30 PM migraine
                // already logged, which the test waits for before adding another; the one added opens a
                // gate of its own.
                let caughtUp = SingleValueSubject<Void>()
                let saved = SingleValueSubject<MigraineEntry>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            if entry.start == twoPM {
                                try? saved.send(entry)
                            } else {
                                try? caughtUp.send()
                            }
                        }.eraseToAnyUnitOfWork()
                    }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.register { migraineLog }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(undoClock) }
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
                let label = "Delete the migraine of Tuesday, December 15, 2026 at 2:00\u{202F}PM"
                let failure = "That migraine wasn't deleted. Try again."
                let expectedLabels = [
                    "Delete the migraine of Tuesday, December 15, 2026 at 3:30\u{202F}PM",
                    "Delete the migraine of Tuesday, December 15, 2026 at 2:00\u{202F}PM"
                ]
                var actualUndoAfter: Bool?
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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: caughtUp.isCompleted, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                            _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == label })
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == label }).tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: failure) }) != nil,
                        timeout: .seconds(5)
                    )
                    // Undo's ten seconds would have run out by now, had the deletion left them running.
                    await undoClock.advance(by: .seconds(10))
                    try await sut.inspection.inspect { view in
                        actualUndoAfter = (try? view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")) != nil
                        actualLabels = try view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "deleteMigraine" })
                            .map { try $0.accessibilityLabel().string() }
                    }
                }
                try await wait(until: saved.isCompleted, timeout: .seconds(5))
                let actualSaved = try await saved.execute()
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }
                let actualUnkept = Container.unkeptMigraines().contains(actualSaved.id)

                #expect(actualUndoAfter == false)
                #expect(actualLabels == expectedLabels)
                #expect(actualSaved.start == twoPM)
                #expect(!actualUnkept)
                verify(healthService).save(.matching { $0.start == twoPM }).called(.once)
                verify(healthService).delete(.any).called(.never)
            }
        }
    }

    // The list is read again once the save ends and before the screen moves on from it, so a
    // migraine still being saved can be listed, here by deleting the 3:30 PM one meanwhile. Its Delete
    // is off until the save ends, since the save's end is kept whether or not the screen shows it;
    // once it ends, deleting it while Undo shows never sends it to Health.
    @Test func aMigraineStillBeingSavedCantBeDeletedUntilItsSavedAndThenNeverGoesToHealth() async throws {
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let saveDone = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    // In the log at once, then held at a gate the test opens, as a write the disk is slow
                    // to confirm.
                    .append(.any).willProduce { entry in
                        DeferredTask {
                            logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } }
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            try? saveDone.send()
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0.removeAll { $0.id == entry.id } } }.eraseToAnyUnitOfWork()
                    }
                // The person has been asked, so the screen showing first copies the 3:30 PM migraine
                // already logged, which the test waits for before adding another.
                let caughtUp = SingleValueSubject<Void>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { try? caughtUp.send() }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.register { migraineLog }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.historyClock.register { AnyClock(undoClock) }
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
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                let earlierLabel = "Delete the migraine of Tuesday, December 15, 2026 at 3:30\u{202F}PM"
                let addedLabel = "Delete the migraine of Tuesday, December 15, 2026 at 2:00\u{202F}PM"
                let emptyLog = "No migraines logged yet. Tap \"I have a migraine\" on Home when one starts."
                let expectedHintWhileSaving = "It can be deleted once it's saved."
                var actualDisabledWhileSaving: Bool?
                var actualHintWhileSaving: String?
                var actualDisabledOnceSaved: Bool?
                var actualUndoAfter: Bool?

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
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: caughtUp.isCompleted, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await saveStarted.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == earlierLabel })
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == earlierLabel }).tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    // Once the 3:30 PM one is deleted, the list read again holds the one being saved.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            if (try? view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == earlierLabel })) != nil {
                                throw InspectionError.notSupported("The list hasn't been read again yet")
                            }
                            _ = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == addedLabel })
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let button = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == addedLabel })
                        actualDisabledWhileSaving = button.isDisabled()
                        actualHintWhileSaving = try button.accessibilityHint().string()
                    }
                    try releaseSave.send()
                    try await saveDone.execute()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let button = try view.find(ViewType.Button.self, where: { try $0.accessibilityLabel().string() == addedLabel })
                        actualDisabledOnceSaved = button.isDisabled()
                        try button.tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: emptyLog) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualUndoAfter = (try? view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")) != nil
                    }
                    // Undo's ten seconds would have run out by now, had the deletion left them running.
                    await undoClock.advance(by: .seconds(10))
                }
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }

                #expect(actualDisabledWhileSaving == true)
                #expect(actualHintWhileSaving == expectedHintWhileSaving)
                #expect(actualDisabledOnceSaved == false)
                #expect(actualUndoAfter == false)
                verify(migraineLog).remove(.matching { $0.start == twoPM }).called(.once)
                verify(healthService).delete(.matching { $0.start == twoPM }).called(.once)
                verify(healthService).save(.matching { $0.start == twoPM }).called(.never)
            }
        }
    }

    @Test func aMigraineBeingSavedWhenTheScreenGoesAwayIsStillKeptInTheLog() async throws {
        final class Presence: ObservableObject {
            @Published var isShown = true
        }
        struct Host: View {
            let screen: HistoryView
            @ObservedObject var presence: Presence
            let onDisappear: () -> Void

            var body: some View {
                if presence.isShown {
                    screen.onDisappear(perform: onDisappear)
                }
            }
        }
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let saveDone = SingleValueSubject<Void>()
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    // Held at a gate the test opens, so the screen goes away mid-save.
                    .append(.any).willProduce { entry in
                        DeferredTask {
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } }
                            try? saveDone.send()
                        }.eraseToAnyUnitOfWork()
                    }
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                // The person has been asked, so the screen showing first copies the 3:30 PM migraine
                // already logged; the one added opens a gate the test waits on, since the screen that
                // would show Undo for it is gone.
                let saved = SingleValueSubject<MigraineEntry>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            if entry.start == twoPM {
                                try? saved.send(entry)
                            }
                        }.eraseToAnyUnitOfWork()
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
                Container.migraineLogStore.register { migraineLog }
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
                let expectedStarts = [twoPM, Date(timeIntervalSince1970: 1_797_348_600)]
                let presence = Presence()

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = Host(screen: sut, presence: presence) { disappeared.yield() }
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(host) {
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await saveStarted.execute()
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    try releaseSave.send()
                }
                try await wait(until: saveDone.isCompleted, timeout: .seconds(5))
                let actualSaved = saveDone.isCompleted
                let actualStarts = logged.withLock { $0 }.map(\.start)
                // No Undo was offered for it, so it is copied to Health once its save lands.
                try await wait(until: saved.isCompleted, timeout: .seconds(5))
                let actualCopied = try await saved.execute()
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }
                let actualUnkept = Container.unkeptMigraines().contains(actualCopied.id)

                #expect(actualSaved)
                #expect(actualStarts == expectedStarts)
                #expect(!actualUnkept)
                verify(migraineLog).append(.matching { $0.start == twoPM }).called(.once)
                verify(healthService).save(.matching { $0.start == twoPM }).called(.once)
            }
        }
    }

    // Leaving the screen ends Undo's wait, so its ten seconds never run out there; the migraine Undo
    // was offered for is kept and copied to Health as the screen goes, not at the next catch-up.
    @Test func aMigraineWhoseUndoTheScreenLeftDuringGoesToHealthAtOnce() async throws {
        final class Presence: ObservableObject {
            @Published var isShown = true
        }
        struct Host: View {
            let screen: HistoryView
            @ObservedObject var presence: Presence
            let onDisappear: () -> Void

            var body: some View {
                if presence.isShown {
                    screen.onDisappear(perform: onDisappear)
                }
            }
        }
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
                let logged = Mutex([MigraineEntry(start: Date(timeIntervalSince1970: 1_797_348_600))])
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in
                        DeferredTask { logged.withLock { $0 = ($0 + [entry]).sorted { $0.start < $1.start } } }.eraseToAnyUnitOfWork()
                    }
                let twoPM = Date(timeIntervalSince1970: 1_797_343_200)
                // The person has been asked, so the screen showing first copies the 3:30 PM migraine
                // already logged, which the test waits for before adding another.
                let caughtUp = SingleValueSubject<Void>()
                let saved = SingleValueSubject<MigraineEntry>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            if entry.start == twoPM {
                                try? saved.send(entry)
                            } else {
                                try? caughtUp.send()
                            }
                        }.eraseToAnyUnitOfWork()
                    }
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.hectopascals)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.migraineLogStore.register { migraineLog }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                // Never advanced, so Undo's time never runs out.
                Container.historyClock.register { AnyClock(undoClock) }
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
                let words = "Migraine added at 2:00\u{202F}PM"
                let presence = Presence()

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = Host(screen: sut, presence: presence) { disappeared.yield() }
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, calendar.timeZone)
                    .environment(\.calendar, calendar)
                try await ViewHosting.host(host) {
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityIdentifier: "historySeries")
                            _ = try view.find(viewWithAccessibilityIdentifier: "deleteMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: caughtUp.isCompleted, timeout: .seconds(5))
                    try await sut.inspection.inspect { view in
                        let panels = view.findAll(PressureTimelinePanel.self)
                        let panel = try #require(panels.first { try $0.actualView().timeline.source == .weather })
                        try panel.actualView().scrub(.drag(twoPM))
                        try panel.actualView().scrub(.lift)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "addMigraine").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: words)
                            _ = try view.find(viewWithAccessibilityIdentifier: "undoAddedMigraine")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    try await Container.healthWriteQueue().enqueue { }
                }
                let actualSaved = try await saved.execute()
                try await Container.healthWriteQueue().enqueue { }

                #expect(actualSaved.start == twoPM)
                #expect(!Container.unkeptMigraines().contains(actualSaved.id))
                verify(healthService).save(.matching { $0.start == twoPM }).called(.once)
            }
        }
    }
}

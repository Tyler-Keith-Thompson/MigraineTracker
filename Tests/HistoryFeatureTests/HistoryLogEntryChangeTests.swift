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
import Synchronization
import Testing
import ViewInspector
import WeatherHistory
@testable import AllWeatherChart
@testable import HistoryFeature

// Changing when an entry in "Your log" started and what kind it was. See HistoryViewTests.swift for
// withMainSerialExecutor and for how the screen is set up: the log is the real one, in memory, unless
// a test steers it, and the list is read after the screen appears and again after each save, so the
// test inspects until what it waits for shows. Each row's button is found by its VoiceOver label,
// which names its entry. The entry was logged before the screen was made, as one logged on Home or
// the watch is.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryLogEntryChangeTests {
    @Test func changeTimeMovesTheEntryToAnyPastTimeAndTheListAndMarksFollow() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let now = Date(timeIntervalSince1970: 1_797_349_920)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for: it says the person was asked, and takes every write.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                // Six hours of weather, so the chart draws and marks the entries.
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: 1_797_349_920).addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(entry).execute()
                try await Container.migraineLogStore().updateTriggers(of: entry, to: Triggers([.stress])).execute()
                let changeLabel = "Change when the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM started"
                let moved = Date(timeIntervalSince1970: 1_797_336_000)
                let movedLabel = "Change when the migraine of Tuesday, December 15, 2026 at 12:00\u{202F}PM started"
                let expectedUpperBound = now
                let expectedEntries = [MigraineEntry(id: entry.id, start: moved, end: nil, severity: nil, triggers: Triggers([.stress]))]
                var actualUpperBound: Date?
                var actualMarks: [MigraineEntry]?
                var actualSheetAfter = true

                let sut = HistoryView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: changeLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: changeLabel).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualUpperBound = try view.find(MigraineStartSheet.self).actualView().range.upperBound
                        try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker().select(date: moved)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityLabel: movedLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualMarks = try view.find(TimelineChart.self).actualView().marks.marked
                        actualSheetAfter = (try? view.find(MigraineStartSheet.self)) != nil
                    }
                }
                let actualEntries = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(actualUpperBound == expectedUpperBound)
                #expect(actualMarks == expectedEntries)
                #expect(!actualSheetAfter)
                #expect(actualEntries == expectedEntries)
                verify(announcements).announce(.value("Migraine moved to Tuesday, December 15, 2026 at 12:00\u{202F}PM")).called(.once)
            }
        }
    }

    @Test func changeKindToJointPainInTheKneesChangesTheListTheMarksAndHealth() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogStore.useProduction()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                // Six hours of weather, so the chart draws and marks the entries.
                let weather = (1 ... 6).map { hour in
                    PressureReading(
                        pressure: Measurement(value: 1_009 + Double(hour), unit: .hectopascals),
                        timestamp: Date(timeIntervalSince1970: 1_797_349_920).addingTimeInterval(Double(-hour) * 3_600),
                        source: .weather
                    )
                }
                try await Container.pressureHistoryStore().append(weather).execute()
                try await Container.migraineLogStore().append(entry).execute()
                let changeLabel = "Change what kind of pain the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM was"
                let changedLabel = "Change what kind of pain the joint pain in the knees of Tuesday, December 15, 2026 at 3:42\u{202F}PM was"
                let expectedEntries = [entry.replacingKind(with: .jointPain(.knees))]
                let expectedChosen = true
                var actualChosen = false
                var actualMarks: [MigraineEntry]?

                let sut = HistoryView()
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: changeLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: changeLabel).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        let picker = try view.find(EntryKindSheet.self)
                        actualChosen = try picker.find(button: "Migraine").accessibilityTraits().contains(.isSelected)
                        try picker.find(button: "Joint pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(EntryKindSheet.self).find(viewWithAccessibilityLabel: "Joint pain in the knees").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityLabel: changedLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualMarks = try view.find(TimelineChart.self).actualView().marks.marked
                    }
                }
                try await Container.healthWriteQueue().enqueue { }
                let actualEntries = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(actualChosen == expectedChosen)
                #expect(actualMarks == expectedEntries)
                #expect(actualEntries == expectedEntries)
                // The catch-up as the screen appeared wrote the migraine; joint pain never goes there.
                verify(healthService)
                    .delete(.value(entry)).called(.once)
                    .save(.matching { $0.kind == .jointPain(.knees) }).called(.never)
                verify(announcements).announce(.value("Changed to joint pain in the knees")).called(.once)
            }
        }
    }

    @Test func changeKindToANamedKindKeepsItsName() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .headache)
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                Container.migraineLogStore.useProduction()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.announcementService.useProduction()
                try await Container.migraineLogStore().append(entry).execute()
                let changeLabel = "Change what kind of pain the headache of Tuesday, December 15, 2026 at 3:42\u{202F}PM was"
                let expectedTitle = "Sinus pain"
                let expectedEntries = [entry.replacingKind(with: .other(name: try PainName("Sinus pain")))]
                var actualTitle: String?

                let sut = HistoryView()
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: changeLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: changeLabel).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(EntryKindSheet.self).find(button: "Other").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(EntryKindSheet.self).find(ViewType.TextField.self).setInput(" Sinus pain ")
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "pickPainName").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(LoggedEntrySummary.self).find(text: expectedTitle)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTitle = try view.find(LoggedEntrySummary.self).find(text: expectedTitle).string()
                    }
                }
                let actualEntries = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                #expect(actualTitle == expectedTitle)
                #expect(actualEntries == expectedEntries)
            }
        }
    }

    @Test func cancellingTheTimeSheetLeavesTheEntryAsItWas() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let logged = Mutex([entry])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .revision.willReturn(0)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .updateStart(of: .any, to: .any).willProduce { _, _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                Container.announcementService.useProduction()
                let changeLabel = "Change when the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM started"
                let expectedTime = "3:42\u{202F}PM"
                var actualSheetAfter = true
                var actualTime: String?

                let sut = HistoryView()
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: changeLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: changeLabel).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker()
                            .select(date: Date(timeIntervalSince1970: 1_797_336_000))
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "cancelMigraineStart").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        actualSheetAfter = (try? view.find(MigraineStartSheet.self)) != nil
                        actualTime = try view.find(LoggedEntrySummary.self).find(text: expectedTime).string()
                    }
                }

                #expect(!actualSheetAfter)
                #expect(actualTime == expectedTime)
                verify(migraineLog).updateStart(of: .any, to: .any).called(.never)
            }
        }
    }

    @Test func aTimeChangeThatIsntSavedSaysSoToVoiceOverTooAndLeavesTheEntryAsItWas() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .revision.willReturn(0)
                    .entries(in: .any).willProduce { _ in DeferredTask { [entry] }.eraseToAnyUnitOfWork() }
                    .updateStart(of: .any, to: .any).willProduce { _, _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let changeLabel = "Change when the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM started"
                let moved = Date(timeIntervalSince1970: 1_797_336_000)
                let expectedFailure = "That change to the migraine wasn't saved. Try again."
                let expectedTitle = "Migraine"
                var actualFailure: String?
                var actualTitle: String?
                var actualSheetAfter = true

                let sut = HistoryView()
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: changeLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: changeLabel).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker().select(date: moved)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "entryChangeFailure")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualFailure = try view.find(viewWithAccessibilityIdentifier: "entryChangeFailure").text().string()
                        actualTitle = try view.find(LoggedEntrySummary.self).find(text: expectedTitle).string()
                        actualSheetAfter = (try? view.find(MigraineStartSheet.self)) != nil
                    }
                }
                try await Container.healthWriteQueue().enqueue { }

                #expect(actualFailure == expectedFailure)
                #expect(actualTitle == expectedTitle)
                #expect(!actualSheetAfter)
                verify(healthService).delete(.any).called(.never)
                verify(announcements).announce(.value(expectedFailure)).called(.once)
            }
        }
    }

    @Test func aKindChangeThatIsntSavedSaysSoToVoiceOverTooAndLeavesTheEntryAsItWas() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .revision.willReturn(0)
                    .entries(in: .any).willProduce { _ in DeferredTask { [entry] }.eraseToAnyUnitOfWork() }
                    .updateKind(of: .any, to: .any).willProduce { _, _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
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
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureHistoryStore.useProduction()
                Container.pressureUnitPreference.register { unitPreference }
                let temperaturePreference = MockTemperatureUnitPreference()
                given(temperaturePreference).unit.willReturn(.fahrenheit)
                Container.temperatureUnitPreference.register { temperaturePreference }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let changeLabel = "Change what kind of pain the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM was"
                let expectedFailure = "That change to the migraine wasn't saved. Try again."
                let expectedTitle = "Migraine"
                var actualFailure: String?
                var actualTitle: String?
                var actualSheetAfter = true

                let sut = HistoryView()
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                            _ = try view.find(viewWithAccessibilityLabel: changeLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: changeLabel).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(EntryKindSheet.self).find(button: "Back pain").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "entryChangeFailure")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualFailure = try view.find(viewWithAccessibilityIdentifier: "entryChangeFailure").text().string()
                        actualTitle = try view.find(LoggedEntrySummary.self).find(text: expectedTitle).string()
                        actualSheetAfter = (try? view.find(EntryKindSheet.self)) != nil
                    }
                }
                try await Container.healthWriteQueue().enqueue { }

                #expect(actualFailure == expectedFailure)
                #expect(actualTitle == expectedTitle)
                #expect(!actualSheetAfter)
                verify(healthService).delete(.any).called(.never)
                verify(announcements).announce(.value(expectedFailure)).called(.once)
            }
        }
    }
}

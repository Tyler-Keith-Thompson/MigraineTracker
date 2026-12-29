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

// What "Your log" says once a change, a deletion or a tap on a trigger ends, on screen where the
// person made it and to VoiceOver, and that the next action needs nothing tapped first. See
// HistoryViewTests.swift for withMainSerialExecutor and for how the screen is set up. Where a note
// stands is read from the order of the log's texts: each row's day, then what the row says.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryLogConfirmationTests {
    @Test func aChangeOfTimeSaysSoInTheEntrysRowWhereItMovedToUntilTheNextAction() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let newest = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let middle = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                // Migraine, the kind "Add a migraine here" adds.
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
                try await Container.migraineLogStore().append(newest).execute()
                try await Container.migraineLogStore().append(middle).execute()
                let changeLabel = "Change when the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM started"
                let otherLabel = "Delete the migraine of Monday, December 14, 2026 at 3:42\u{202F}PM"
                let moved = Date(timeIntervalSince1970: 1_797_176_520)
                let expected = "Migraine moved to Sunday, December 13, 2026 at 3:42\u{202F}PM"
                var actualTexts: [String] = []
                var askedAtOnce = false
                var noteAfterAsking = true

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
                        try view.find(viewWithAccessibilityIdentifier: "migraineStartPicker").datePicker().select(date: moved)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "saveMigraineStart").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "entryChangeSaved")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTexts = try view.find(HistoryLog.self).findAll(ViewType.Text.self).map { try $0.string() }
                        try view.find(viewWithAccessibilityLabel: otherLabel).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(ViewType.ConfirmationDialog.self)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        askedAtOnce = true
                        noteAfterAsking = (try? view.find(viewWithAccessibilityIdentifier: "entryChangeSaved")) != nil
                    }
                }

                let noteAt = actualTexts.firstIndex(of: expected)
                let movedRowAt = actualTexts.firstIndex(of: "Sunday, December 13, 2026")
                let otherRowAt = actualTexts.firstIndex(of: "Monday, December 14, 2026")

                #expect(actualTexts.filter { $0 == expected }.count == 1)
                #expect(try #require(otherRowAt) < #require(movedRowAt))
                #expect(try #require(movedRowAt) < #require(noteAt))
                #expect(askedAtOnce)
                #expect(!noteAfterAsking)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    // Of two headaches with Headaches picked, one becomes joint pain, which the filter then hides.
    @Test func aChangeOfKindTheFilterHidesSaysSoAtTheTopOfTheLog() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let changed = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .headache)
                let headache = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920), kind: .headache)
                let migraine = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_176_520))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                // Migraine, the kind "Add a migraine here" adds.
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
                try await Container.migraineLogStore().append(changed).execute()
                try await Container.migraineLogStore().append(headache).execute()
                try await Container.migraineLogStore().append(migraine).execute()
                let changeLabel = "Change what kind of pain the headache of Tuesday, December 15, 2026 at 3:42\u{202F}PM was"
                let expected = "Changed to joint pain in the knees"
                var actualTexts: [String] = []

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
                        try view.find(button: "Headache").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: changeLabel).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(EntryKindSheet.self).find(button: "Joint pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(EntryKindSheet.self).find(viewWithAccessibilityLabel: "Joint pain in the knees").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "entryChangeSaved")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTexts = try view.find(HistoryLog.self).findAll(ViewType.Text.self).map { try $0.string() }
                    }
                }

                let noteAt = actualTexts.firstIndex(of: expected)
                let firstRowAt = actualTexts.firstIndex(of: "Monday, December 14, 2026")

                #expect(!actualTexts.contains("Tuesday, December 15, 2026"))
                #expect(try #require(noteAt) < #require(firstRowAt))
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    @Test func aChangeOfKindSaysSoInTheEntrysRow() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                // Migraine, the kind "Add a migraine here" adds.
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
                try await Container.migraineLogStore().append(entry).execute()
                let changeLabel = "Change what kind of pain the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM was"
                let triggersLabel = "Add what came before the joint pain in the knees of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let expected = "Changed to joint pain in the knees"
                var actualTexts: [String] = []
                var noteWithTogglesOpen = true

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
                        try view.find(EntryKindSheet.self).find(button: "Joint pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(EntryKindSheet.self).find(viewWithAccessibilityLabel: "Joint pain in the knees").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "entryChangeSaved")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTexts = try view.find(HistoryLog.self).findAll(ViewType.Text.self).map { try $0.string() }
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: triggersLabel).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(button: "Stress")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        noteWithTogglesOpen = (try? view.find(viewWithAccessibilityIdentifier: "entryChangeSaved")) != nil
                    }
                }

                let noteAt = actualTexts.firstIndex(of: expected)
                let rowAt = actualTexts.firstIndex(of: "Tuesday, December 15, 2026")

                #expect(try #require(rowAt) < #require(noteAt))
                #expect(!noteWithTogglesOpen)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    @Test func aDeletionSaysSoWhereTheRowWasUntilTheNextAction() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let newest = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let middle = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
                let oldest = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_176_520))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                // Migraine, the kind "Add a migraine here" adds.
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
                try await Container.migraineLogStore().append(newest).execute()
                try await Container.migraineLogStore().append(middle).execute()
                try await Container.migraineLogStore().append(oldest).execute()
                let deleteLabel = "Delete the migraine of Monday, December 14, 2026 at 3:42\u{202F}PM"
                let changeLabel = "Change when the migraine of Sunday, December 13, 2026 at 3:42\u{202F}PM started"
                let expected = "Migraine of Monday, December 14, 2026 at 3:42\u{202F}PM deleted"
                var actualTexts: [String] = []
                var sheetOpened = false
                var noteWithSheetOpen = true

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
                            _ = try view.find(viewWithAccessibilityLabel: deleteLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: deleteLabel).button().tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(ViewType.ConfirmationDialog.self)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "entryDeleted")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTexts = try view.find(HistoryLog.self).findAll(ViewType.Text.self).map { try $0.string() }
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: changeLabel).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        sheetOpened = (try? view.find(MigraineStartSheet.self)) != nil
                        noteWithSheetOpen = (try? view.find(viewWithAccessibilityIdentifier: "entryDeleted")) != nil
                    }
                }

                let newestAt = actualTexts.firstIndex(of: "Tuesday, December 15, 2026")
                let noteAt = actualTexts.firstIndex(of: expected)
                let oldestAt = actualTexts.firstIndex(of: "Sunday, December 13, 2026")

                #expect(try #require(newestAt) < #require(noteAt))
                #expect(try #require(noteAt) < #require(oldestAt))
                #expect(sheetOpened)
                #expect(!noteWithSheetOpen)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    @Test func deletingTheOnlyEntrySaysSoOverTheEmptyLogAndNoLongerOnceTheLogOpensAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                // Migraine, the kind "Add a migraine here" adds.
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
                try await Container.migraineLogStore().append(entry).execute()
                let deleteLabel = "Delete the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let expected = "Migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM deleted"
                let expectedEmpty = "No migraines logged yet. Tap \"I have a migraine\" on Home when one starts."
                var actualTexts: [String] = []
                var noteOnceReopened = true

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
                            _ = try view.find(viewWithAccessibilityLabel: deleteLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: deleteLabel).button().tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(ViewType.ConfirmationDialog.self)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "entryDeleted")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTexts = try view.find(HistoryLog.self).findAll(ViewType.Text.self).map { try $0.string() }
                    }
                    // The back button is the navigation stack's own, which ViewInspector can't tap.
                    try await sut.inspection.inspect { view in
                        try view.navigationStack().scrollView(0).navigationDestination().set(isPresented: false)
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityIdentifier: "yourLog").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        noteOnceReopened = (try? view.find(viewWithAccessibilityIdentifier: "entryDeleted")) != nil
                    }
                }

                let noteAt = actualTexts.firstIndex(of: expected)
                let emptyAt = actualTexts.firstIndex(of: expectedEmpty)

                #expect(try #require(noteAt) < #require(emptyAt))
                #expect(!noteOnceReopened)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    @Test func aDeletionThatFailsSaysSoInTheEntrysRowUntilThePersonAsksAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let newest = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let middle = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .revision.willReturn(0)
                    .entries(in: .any).willProduce { _ in DeferredTask { [middle, newest] }.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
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
                // Migraine, the kind "Add a migraine here" adds.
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
                let deleteLabel = "Delete the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let expected = "That migraine wasn't deleted. Try again."
                var actualTexts: [String] = []
                var failureWhileAsking = true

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
                            _ = try view.find(viewWithAccessibilityLabel: deleteLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: deleteLabel).button().tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(ViewType.ConfirmationDialog.self)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "entryDeleteFailure")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualTexts = try view.find(HistoryLog.self).findAll(ViewType.Text.self).map { try $0.string() }
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: deleteLabel).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(ViewType.ConfirmationDialog.self)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        failureWhileAsking = (try? view.find(viewWithAccessibilityIdentifier: "entryDeleteFailure")) != nil
                    }
                }

                let rowAt = actualTexts.firstIndex(of: "Tuesday, December 15, 2026")
                let failureAt = actualTexts.firstIndex(of: expected)
                let nextRowAt = actualTexts.firstIndex(of: "Monday, December 14, 2026")

                #expect(try #require(rowAt) < #require(failureAt))
                #expect(try #require(failureAt) < #require(nextRowAt))
                #expect(!failureWhileAsking)
                verify(announcements).announce(.value(expected)).called(.once)
            }
        }
    }

    // The save is held open: its line holds its place, hidden, until the save ends.
    @Test func aToggleSaysWhatIsSavedOnceTheSaveEndsAndNothingBefore() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                let stored = LockIsolated(entry)
                let asked = SingleValueSubject<Void>()
                let finish = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .revision.willReturn(0)
                    .entries(in: .any).willProduce { _ in DeferredTask { [stored.value] }.eraseToAnyUnitOfWork() }
                    .updateTriggers(of: .any, to: .any).willProduce { entry, triggers in
                        DeferredTask {
                            try? asked.send()
                            try await finish.execute()
                            stored.setValue(entry.replacingTriggers(with: triggers))
                        }.eraseToAnyUnitOfWork()
                    }
                Container.migraineLogStore.register { migraineLog }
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
                // Migraine, the kind "Add a migraine here" adds.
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
                let addLabel = "Add what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let doneLabel = "Done with what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let editLabel = "Edit what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let expectedOn = "Saved: stress"
                let expectedOff = "Saved: nothing came before it"
                var shownWhileSaving = true
                var actualOn: String?
                var shownOnceReopened = true
                var actualOff: String?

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
                            _ = try view.find(viewWithAccessibilityLabel: addLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: addLabel).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(button: "Stress")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Stress").tap()
                    }
                    try await asked.execute()
                    try await sut.inspection.inspect { view in
                        shownWhileSaving = (try? view.find(viewWithAccessibilityIdentifier: "triggersSaved")) != nil
                    }
                    verify(announcements).announce(.any).called(.never)
                    try finish.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "triggersSaved")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualOn = try view.find(viewWithAccessibilityIdentifier: "triggersSaved").find(ViewType.Text.self).string()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: doneLabel).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: editLabel).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(button: "Stress")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        shownOnceReopened = (try? view.find(viewWithAccessibilityIdentifier: "triggersSaved")) != nil
                        try view.find(button: "Stress").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "triggersSaved")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualOff = try view.find(viewWithAccessibilityIdentifier: "triggersSaved").find(ViewType.Text.self).string()
                    }
                }

                #expect(!shownWhileSaving)
                #expect(actualOn == expectedOn)
                #expect(!shownOnceReopened)
                #expect(actualOff == expectedOff)
                verify(announcements)
                    .announce(.value(expectedOn)).called(.once)
                    .announce(.value(expectedOff)).called(.once)
            }
        }
    }

    // A toggle saved, then another entry deleted with the toggles still open.
    @Test func onlyTheLastActionInTheLogIsConfirmed() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let newest = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let middle = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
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
                // Migraine, the kind "Add a migraine here" adds.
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
                try await Container.migraineLogStore().append(newest).execute()
                try await Container.migraineLogStore().append(middle).execute()
                let addLabel = "Add what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let deleteLabel = "Delete the migraine of Monday, December 14, 2026 at 3:42\u{202F}PM"
                var togglesOpen = false
                var triggersNoteShown = true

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
                            _ = try view.find(viewWithAccessibilityLabel: addLabel)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: addLabel).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(button: "Stress")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Stress").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "triggersSaved")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: deleteLabel).button().tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(ViewType.ConfirmationDialog.self)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(viewWithAccessibilityIdentifier: "entryDeleted")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        togglesOpen = (try? view.find(button: "Stress")) != nil
                        triggersNoteShown = (try? view.find(viewWithAccessibilityIdentifier: "triggersSaved")) != nil
                    }
                }

                #expect(togglesOpen)
                #expect(!triggersNoteShown)
            }
        }
    }
}

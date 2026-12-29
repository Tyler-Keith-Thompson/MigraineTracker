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

// What came before each entry in "Your log". See HistoryViewTests.swift for withMainSerialExecutor
// and for how the screen is set up: the log is the real one, in memory, and the list is read after
// the screen appears and again after each save, so the test inspects until what it waits for shows.
// Each row's button is found by its VoiceOver label, which names its entry.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HistoryViewTriggerTests {
    @Test func aRowSaysWhatCameBeforeItsEntryAndOffersToEditIt() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let tagged = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let untagged = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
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
                Container.announcementService.useProduction()
                try await Container.migraineLogStore().append(tagged).execute()
                try await Container.migraineLogStore().append(untagged).execute()
                try await Container.migraineLogStore()
                    .updateTriggers(of: tagged, to: Triggers([.stress, .poorSleep], other: try TriggerName("Long drive")))
                    .execute()
                let expectedLine = "Before it: poor sleep, stress, Long drive"
                let expectedTitles = ["Edit what came before it", "Add what came before it"]
                let expectedLabels = [
                    "Edit what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM",
                    "Add what came before the migraine of Monday, December 14, 2026 at 3:42\u{202F}PM"
                ]
                let expectedLineCount = 1
                var actualLineCount = 0
                var actualTitles: [String] = []
                var actualLabels: [String] = []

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
                            _ = try view.find(text: expectedLine)
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualLineCount = view.findAll(ViewType.Text.self, where: { try $0.string().hasPrefix("Before it:") }).count
                        let buttons = view.findAll(ViewType.Button.self, where: { try $0.accessibilityIdentifier() == "editTriggers" })
                        actualTitles = try buttons.map { try $0.labelView().text().string() }
                        actualLabels = try buttons.map { try $0.accessibilityLabel().string() }
                    }
                }

                #expect(actualLineCount == expectedLineCount)
                #expect(actualTitles == expectedTitles)
                #expect(actualLabels == expectedLabels)
            }
        }
    }

    @Test func theRowsButtonOpensTheTogglesThereEachSavesAndDoneClosesThem() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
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
                Container.announcementService.useProduction()
                try await Container.migraineLogStore().append(entry).execute()
                try await Container.migraineLogStore().append(other).execute()
                let addLabel = "Add what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let doneLabel = "Done with what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let editLabel = "Edit what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let otherLabel = "Add what came before the migraine of Monday, December 14, 2026 at 3:42\u{202F}PM"
                let expectedLine = "Before it: caffeine"
                let expectedTriggers = [Triggers(), Triggers([.caffeine])]
                var pickersOpen = 0
                var pickersAfterOtherRow = 0
                var pickersAfterDone = 1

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
                    // The toggles open once the log's copy of the entry is read.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Caffeine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        pickersOpen = view.findAll(ViewType.Text.self, where: { try $0.string() == "Anything that came before it?" }).count
                        try view.find(button: "Caffeine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: expectedLine)
                            guard try !view.find(button: "Caffeine").isDisabled() else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: doneLabel).button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        pickersAfterDone = view.findAll(ViewType.Text.self, where: { try $0.string() == "Anything that came before it?" }).count
                        _ = try view.find(viewWithAccessibilityLabel: editLabel)
                        try view.find(viewWithAccessibilityLabel: otherLabel).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Caffeine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        pickersAfterOtherRow = view.findAll(ViewType.Text.self, where: { try $0.string() == "Anything that came before it?" }).count
                    }
                }
                let actual = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(pickersOpen == 1)
                #expect(pickersAfterDone == 0)
                #expect(pickersAfterOtherRow == 1)
                #expect(actual.map(\.triggers) == expectedTriggers)
            }
        }
    }

    @Test func deletingTheEntryWhoseTogglesAreOpenClosesThem() async throws {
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
                Container.announcementService.useProduction()
                try await Container.migraineLogStore().append(entry).execute()
                let addLabel = "Add what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let deleteLabel = "Delete the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                var pickersOpen = 0
                var pickersAfter = 1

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
                    // The toggles open once the log's copy of the entry is read.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Stress") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        pickersOpen = view.findAll(ViewType.Text.self, where: { try $0.string() == "Anything that came before it?" }).count
                        try view.find(viewWithAccessibilityLabel: deleteLabel).button().tap()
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
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityLabel: deleteLabel) }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        pickersAfter = view.findAll(ViewType.Text.self, where: { try $0.string() == "Anything that came before it?" }).count
                    }
                }

                #expect(pickersOpen == 1)
                #expect(pickersAfter == 0)
            }
        }
    }

    @Test func theTogglesOpenFromTheLogsCopySoATapOverAStaleListKeepsWhatWasSavedMeanwhile() async throws {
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
                Container.announcementService.useProduction()
                try await Container.migraineLogStore().append(entry).execute()
                let addLabel = "Add what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let expectedTriggers = [Triggers([.stress, .poorSleep])]
                let expectedLine = "Before it: poor sleep, stress"
                var stressSelectedOnOpen = false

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
                    // Saved after the list was read, as a save whose end the list missed leaves it.
                    try await Container.migraineLogStore().updateTriggers(of: entry, to: Triggers([.stress])).execute()
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: addLabel).button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: "Before it: stress")
                            _ = try view.find(button: "Poor sleep")
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        stressSelectedOnOpen = try view.find(button: "Stress").accessibilityTraits().contains(.isSelected)
                        try view.find(button: "Poor sleep").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            _ = try view.find(text: expectedLine)
                            guard try !view.find(button: "Poor sleep").isDisabled() else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let actual = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(stressSelectedOnOpen)
                #expect(actual.map(\.triggers) == expectedTriggers)
            }
        }
    }

    @Test func aSaveOfTriggersWhoseTogglesADeletionClosedStillShowsInTheListUntilTheEntryGoes() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
                // The save of the triggers and the removal each run until the test lets them end.
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let removeStarted = SingleValueSubject<Void>()
                let releaseRemove = SingleValueSubject<Void>()
                let logged = Mutex([entry])
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { logged.withLock { $0 } }.eraseToAnyUnitOfWork() }
                    .updateTriggers(of: .any, to: .any).willProduce { changed, triggers in
                        DeferredTask {
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            logged.withLock { $0 = $0.map { $0.id == changed.id ? $0.replacingTriggers(with: triggers) : $0 } }
                        }.eraseToAnyUnitOfWork()
                    }
                    .remove(.any).willProduce { removed in
                        DeferredTask {
                            try? removeStarted.send()
                            try await releaseRemove.execute()
                            logged.withLock { $0.removeAll { $0.id == removed.id } }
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
                Container.announcementService.useProduction()
                let addLabel = "Add what came before the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let deleteLabel = "Delete the migraine of Tuesday, December 15, 2026 at 3:42\u{202F}PM"
                let expectedLine = "Before it: stress"
                let question = "Anything that came before it?"
                var pickersWhileDeleting = 1
                var pickersAfter = 1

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
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Stress") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Stress").tap()
                    }
                    try await saveStarted.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: deleteLabel).button().tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(ViewType.ConfirmationDialog.self).find(button: "Delete").tap()
                    }
                    try await removeStarted.execute()
                    try await sut.inspection.inspect { view in
                        pickersWhileDeleting = view.findAll(ViewType.Text.self, where: { try $0.string() == question }).count
                    }
                    try releaseSave.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedLine) }) != nil,
                        timeout: .seconds(5)
                    )
                    try releaseRemove.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(viewWithAccessibilityLabel: deleteLabel) }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        pickersAfter = view.findAll(ViewType.Text.self, where: { try $0.string() == question }).count
                    }
                }

                #expect(pickersWhileDeleting == 0)
                #expect(pickersAfter == 0)
                #expect(logged.withLock { $0.isEmpty })
                verify(migraineLog)
                    .updateTriggers(of: .any, to: .value(Triggers([.stress]))).called(.once)
                    .remove(.any).called(.once)
            }
        }
    }
}

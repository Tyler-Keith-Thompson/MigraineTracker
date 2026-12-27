import Afluent
import AfluentTesting
import Announcements
import BarometerService
import Clocks
import ConcurrencyExtras
import DependencyInjection
import Foundation
import HealthService
import HistoryBackfill
import Hunches
import KeySharing
import LocationService
import MigraineLog
import MigraineLogging
import MigraineRiskService
import Mockable
import PressureHistory
import PressureUnits
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature

// Logging the kind just logged again: off while Undo shows, then asked about; and what VoiceOver says
// after a tap. The clock's first time is the first entry's start and its second every one after; Undo's
// clock is a test clock. See HomeViewMigraineLogTests.swift for the polling and the serial executor.
// 2026-12-15T15:42Z is 1_797_349_320.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewRepeatedLogTests {
    @Test func aTapForTheSameKindOnceUndosTimeRanOutAsksAndCancelLogsNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second)
                let undoClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for. It says the person wasn't asked, so loading the
                // screen reads no time to write the migraines before it with, and the clock's first time is the
                // first entry's.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatedLogTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "You logged a migraine at 3:42\u{202F}PM. Log another?"
                let expectedStarts = [first]
                var actualTitle: String?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: MigraineLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let dialog = try view.find(ViewType.ConfirmationDialog.self)
                        actualTitle = try dialog.title().string()
                        try dialog.find(button: "Cancel").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) == nil,
                        timeout: .seconds(5)
                    )
                }
                let actual = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actualTitle == expectedTitle)
                #expect(actual.map(\.start) == expectedStarts)
            }
        }
    }

    @Test func logAnotherLogsOneMoreStartingWhenItIsTapped() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second)
                let undoClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for. It says the person wasn't asked, so loading the
                // screen reads no time to write the migraines before it with, and the clock's first time is the
                // first entry's.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatedLogTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.jointPain(.knees))
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "You logged joint pain in the knees at 3:42\u{202F}PM. Log another?"
                let secondWords = "Joint pain in the knees logged at 3:43\u{202F}PM"
                let expectedStarts = [first, second]
                let expectedKinds: [PainKind] = [.jointPain(.knees), .jointPain(.knees)]
                var actualTitle: String?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have joint pain in my knees").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: MigraineLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have joint pain in my knees").tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let dialog = try view.find(ViewType.ConfirmationDialog.self)
                        actualTitle = try dialog.title().string()
                        try dialog.find(button: "Log another").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: secondWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let actual = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actualTitle == expectedTitle)
                #expect(actual.map(\.start) == expectedStarts)
                #expect(actual.map(\.kind) == expectedKinds)
            }
        }
    }

    @Test func thePanelAsksBeforeItLogsTheKindJustLoggedWhileUndoStillShows() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second)
                let undoClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for. It says the person wasn't asked, so loading the
                // screen reads no time to write the migraines before it with, and the clock's first time is the
                // first entry's.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatedLogTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedTitle = "You logged a migraine at 3:42\u{202F}PM. Log another?"
                let expectedStarts = [first]
                var actualTitle: String?
                var actualUndoAfter: Bool?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Log another kind of pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Migraine").tap()
                    }
                    // The dialog shows on the view's next update, not at the tap.
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let dialog = try view.find(ViewType.ConfirmationDialog.self)
                        actualTitle = try dialog.title().string()
                        try dialog.find(button: "Cancel").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        actualUndoAfter = (try? view.find(button: "Undo")) != nil
                    }
                }
                let actual = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actualTitle == expectedTitle)
                #expect(actual.map(\.start) == expectedStarts)
                #expect(actualUndoAfter == true)
            }
        }
    }

    @Test func anotherKindIsLoggedOnceUndosTimeRanOutWithoutAsking() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second)
                let undoClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for. It says the person wasn't asked, so loading the
                // screen reads no time to write the migraines before it with, and the clock's first time is the
                // first entry's.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatedLogTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let secondWords = "Headache logged at 3:43\u{202F}PM"
                let expectedKinds: [PainKind] = [.migraine, .headache]

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: MigraineLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Log another kind of pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: secondWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let actual = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actual.map(\.kind) == expectedKinds)
            }
        }
    }

    // 7,201 seconds after the first, a second past the two hours.
    @Test func aMigraineMoreThanTwoHoursAfterTheLastIsLoggedWithoutAsking() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_356_521)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second)
                let undoClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for. It says the person wasn't asked, so loading the
                // screen reads no time to write the migraines before it with, and the clock's first time is the
                // first entry's.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatedLogTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let secondWords = "Migraine logged at 5:42\u{202F}PM"
                let expectedStarts = [first, second]

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: MigraineLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: secondWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let actual = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actual.map(\.start) == expectedStarts)
            }
        }
    }

    @Test func voiceOverSaysAMigraineWasLoggedAndRemovedOnceEach() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second)
                let undoClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for. It says the person wasn't asked, so loading the
                // screen reads no time to write the migraines before it with, and the clock's first time is the
                // first entry's.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatedLogTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let loggedWords = "Migraine logged at 3:42\u{202F}PM"
                let removedWords = "Migraine removed"

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Undo").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: removedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(announcements).announce(.value(loggedWords)).called(.once)
                verify(announcements).announce(.value(removedWords)).called(.once)
                verify(announcements).announce(.any).called(.exactly(2))
            }
        }
    }

    @Test func voiceOverSaysNothingMoreAsUndosTimeRunsOut() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second)
                let undoClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for. It says the person wasn't asked, so loading the
                // screen reads no time to write the migraines before it with, and the clock's first time is the
                // first entry's.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatedLogTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                let announcements = MockAnnouncementService()
                given(announcements).announce(.any).willReturn()
                Container.announcementService.register { announcements }
                let loggedWords = "Migraine logged at 3:42\u{202F}PM"

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: MigraineLogState.undoTime)
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) == nil,
                        timeout: .seconds(5)
                    )
                }

                verify(announcements).announce(.value(loggedWords)).called(.once)
                verify(announcements).announce(.any).called(.once)
            }
        }
    }

    // The entry's fields don't matter to what a tap feels like.
    @Test func aSavedEntryFeelsLikeSuccessAndAFailedSaveLikeAnError() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let states: [MigraineLogState] = [
            .ready, .saving(entry), .logged(entry), .kept(entry), .removing(entry), .removed(entry), .notRemoved(entry), .failed(entry)
        ]
        let expected: [SensoryFeedback?] = [nil, nil, .success, nil, nil, nil, nil, .error]

        let actual = states.map(\.feedback)

        #expect(actual == expected)
    }
}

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
import SwiftUI
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature
@testable import PressureUnits

// "Anything that came before it?" under the words a log leaves. As in HomeViewMigraineLogTests.swift,
// the barometer never yields a reading, the clock is a mock, and Undo's clock is a TestClock nobody
// advances, so Undo stays. Each save of the triggers is written after it returns, on the main
// actor's serial executor, so the test inspects until it shows (`wait(until:timeout:)`).
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewTriggerTests {
    @Test func theTogglesShowOnlyOnceAnEntryIsLoggedAndGoWithUndo() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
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
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTriggerTests.\(UUID().uuidString)"))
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
                let question = "Anything that came before it?"
                var shownBefore = true
                var shownAfterUndo = true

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
                        shownBefore = (try? view.find(text: question)) != nil
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: question) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Undo").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine removed") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        shownAfterUndo = (try? view.find(text: question)) != nil
                    }
                }

                #expect(!shownBefore)
                #expect(!shownAfterUndo)
            }
        }
    }

    @Test func aToggleSavesItsTriggerOnTheEntryJustLoggedAndShowsSelected() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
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
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTriggerTests.\(UUID().uuidString)"))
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
                let expectedTriggers = [Triggers([.stress, .poorSleep])]
                let expectedNote = "Saved: poor sleep, stress"
                var actualNote: String?
                var stressSelected = false
                var alcoholSelected = true
                var undoShown = false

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
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Stress") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Stress").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try !view.find(button: "Poor sleep").isDisabled() else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Poor sleep").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try !view.find(button: "Alcohol").isDisabled() else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        stressSelected = try view.find(button: "Stress").accessibilityTraits().contains(.isSelected)
                        alcoholSelected = try view.find(button: "Alcohol").accessibilityTraits().contains(.isSelected)
                        actualNote = try view.find(viewWithAccessibilityIdentifier: "triggersSaved").find(ViewType.Text.self).string()
                        undoShown = (try? view.find(button: "Undo")) != nil
                    }
                }
                let actual = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actual.map(\.triggers) == expectedTriggers)
                #expect(stressSelected)
                #expect(!alcoholSelected)
                #expect(undoShown)
                #expect(actualNote == expectedNote)
                verify(announcements)
                    .announce(.value("Saved: stress")).called(.once)
                    .announce(.value(expectedNote)).called(.once)
            }
        }
    }

    @Test func aSaveThatFailsSaysSoAndLeavesTheToggleAsItWas() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                    .updateTriggers(of: .any, to: .any).willProduce { _, _ in
                        DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork()
                    }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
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
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTriggerTests.\(UUID().uuidString)"))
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
                let failure = "That wasn't saved. Try again."
                var stressSelected = true
                var stressEnabled = false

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
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Stress") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Stress").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: failure) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        stressSelected = try view.find(button: "Stress").accessibilityTraits().contains(.isSelected)
                        stressEnabled = try !view.find(button: "Stress").isDisabled()
                    }
                }

                #expect(!stressSelected)
                #expect(stressEnabled)
                verify(announcements).announce(.value(failure)).called(.once)
                verify(migraineLog).updateTriggers(of: .any, to: .value(Triggers([.stress]))).called(.once)
            }
        }
    }

    @Test func otherAsksForANameRefusesAnEmptyOrLongOneAndSavesAGoodOne() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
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
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTriggerTests.\(UUID().uuidString)"))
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
                let tooLong = String(repeating: "a", count: 65)
                let expectedEmptyProblem = "Type a name first."
                let expectedLongProblem = "That name is too long. Try a shorter one."
                let expectedTriggers = [Triggers(other: try TriggerName("Long drive"))]
                var emptyProblem: String?
                var longProblem: String?
                var otherSelected = false
                var fieldShown = true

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
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Other") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Other").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(viewWithAccessibilityLabel: "Add it").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        emptyProblem = try view.find(viewWithAccessibilityIdentifier: "triggerNameProblem").text().string()
                        try view.find(ViewType.TextField.self).setInput(tooLong)
                        try view.find(viewWithAccessibilityLabel: "Add it").button().tap()
                    }
                    try await sut.inspection.inspect { view in
                        longProblem = try view.find(viewWithAccessibilityIdentifier: "triggerNameProblem").text().string()
                        try view.find(ViewType.TextField.self).setInput("  Long drive ")
                        try view.find(viewWithAccessibilityLabel: "Add it").button().tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try !view.find(button: "Other: Long drive").isDisabled() else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        otherSelected = try view.find(button: "Other: Long drive").accessibilityTraits().contains(.isSelected)
                        fieldShown = (try? view.find(ViewType.TextField.self)) != nil
                    }
                }
                let actual = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(emptyProblem == expectedEmptyProblem)
                #expect(longProblem == expectedLongProblem)
                #expect(otherSelected)
                #expect(!fieldShown)
                #expect(actual.map(\.triggers) == expectedTriggers)
            }
        }
    }

    @Test func theBigButtonStillLogsItsKindWithOneTapWhileAnotherKindsTogglesShow() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock)
                    .now.willReturn(first)
                    .now.willReturn(second)
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                // Health is a copy the screen never waits for. It says the person wasn't asked, so loading the
                // screen reads no time to write the migraines before it with, and the clock's first time is the
                // first migraine's.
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
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTriggerTests.\(UUID().uuidString)"))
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
                let secondWords = "Migraine logged at 3:43\u{202F}PM"
                let expectedStarts = [first, second]
                var stressSelected = true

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
                        try view.find(button: "Log another kind of pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Stress") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Stress").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in
                            guard try !view.find(button: "Stress").isDisabled() else { throw CancellationError() }
                        }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: secondWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        stressSelected = try view.find(button: "Stress").accessibilityTraits().contains(.isSelected)
                    }
                }
                let actual = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actual.map(\.start).sorted() == expectedStarts)
                #expect(!stressSelected)
            }
        }
    }

    @Test func undoWhileTheTriggersSaveLeavesNoTogglesAndTheNextEntryStartsWithNone() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                // The save of the triggers runs until the test lets it end.
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let saveEnded = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                    .updateTriggers(of: .any, to: .any).willProduce { _, _ in
                        DeferredTask {
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            try? saveEnded.send()
                        }.eraseToAnyUnitOfWork()
                    }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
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
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTriggerTests.\(UUID().uuidString)"))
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
                let question = "Anything that came before it?"
                var shownAfterRelease = true
                var stressSelectedNext = true
                var stressEnabledNext = false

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
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Stress") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Stress").tap()
                    }
                    try await saveStarted.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Undo").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine removed") }) != nil,
                        timeout: .seconds(5)
                    )
                    try releaseSave.send()
                    try await saveEnded.execute()
                    try await sut.inspection.inspect { view in
                        shownAfterRelease = (try? view.find(text: question)) != nil
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: question) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        stressSelectedNext = try view.find(button: "Stress").accessibilityTraits().contains(.isSelected)
                        stressEnabledNext = try !view.find(button: "Stress").isDisabled()
                    }
                }

                #expect(!shownAfterRelease)
                #expect(!stressSelectedNext)
                #expect(stressEnabledNext)
                verify(migraineLog).updateTriggers(of: .any, to: .value(Triggers([.stress]))).called(.once)
            }
        }
    }

    @Test func leavingTheScreenWhileTheTriggersSaveStillSavesThemAndTheScreenComesBackWithoutToggles() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                // The save of the triggers runs until the test lets it end.
                let saveStarted = SingleValueSubject<Void>()
                let releaseSave = SingleValueSubject<Void>()
                let saveEnded = SingleValueSubject<Void>()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                    .remove(.any).willProduce { _ in DeferredTask {}.eraseToAnyUnitOfWork() }
                    .updateTriggers(of: .any, to: .any).willProduce { _, _ in
                        DeferredTask {
                            try? saveStarted.send()
                            try await releaseSave.execute()
                            try? saveEnded.send()
                        }.eraseToAnyUnitOfWork()
                    }
                let clock = MockWallClock()
                given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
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
                Container.homeClock.register { AnyClock(TestClock()) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewTriggerTests.\(UUID().uuidString)"))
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
                let question = "Anything that came before it?"
                var shownOnReturn = true

                let sut = HomeView()
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    let inspection = sut.inspection
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Stress") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Stress").tap()
                    }
                    try await saveStarted.execute()
                }
                try releaseSave.send()
                try await saveEnded.execute()
                // The screen as the person finds it on coming back: a new one, as the root view makes.
                let returned = HomeView()
                let returnedInspection = returned.inspection
                try await ViewHosting.host(
                    returned
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    try await wait(
                        until: (try? await returnedInspection.inspect { view in _ = try view.find(button: "I have a migraine") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await returned.inspection.inspect { view in
                        shownOnReturn = (try? view.find(text: question)) != nil
                    }
                }

                #expect(!shownOnReturn)
                verify(migraineLog)
                    .updateTriggers(of: .any, to: .value(Triggers([.stress]))).called(.once)
                    .remove(.any).called(.never)
            }
        }
    }
}

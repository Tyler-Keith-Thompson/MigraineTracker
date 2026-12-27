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

// A tap for a kind the log already holds within two hours, wherever it was logged: asked about, or
// saved when the log holds none, can't be read or doesn't answer. Set up as HomeViewRepeatedLogTests:
// the barometer never yields a reading, Health says the person wasn't asked, so loading the screen
// reads neither the clock nor the log, and the home clock is a test clock. The log is real and in
// memory except where a test steers its reads. See HomeViewTests.swift for withMainSerialExecutor.
// 2026-12-15T15:42Z is 1_797_349_320.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewRepeatInLogTests {
    @Test func aRepeatIsAskedAboutAfterLeavingHomeAndComingBack() async throws {
        final class Selection: ObservableObject {
            @Published var tab = 0
        }
        struct Host: View {
            let screen: HomeView
            @ObservedObject var selection: Selection
            let onAppear: () -> Void
            let onDisappear: () -> Void

            var body: some View {
                TabView(selection: $selection.tab) {
                    screen
                        .onAppear(perform: onAppear)
                        .onDisappear(perform: onDisappear)
                        .tag(0)
                    Text("Elsewhere").tag(1)
                }
            }
        }
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let (appearances, appeared) = AsyncStream.makeStream(of: Void.self)
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                let selection = Selection()
                let expectedTitle = "You logged a migraine at 3:42\u{202F}PM. Log another?"
                let expectedStarts = [first]
                var actualTitle: String?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                let host = Host(screen: sut, selection: selection, onAppear: { appeared.yield() }, onDisappear: { disappeared.yield() })
                    .environment(\.locale, Locale(identifier: "en_US"))
                    .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                try await ViewHosting.host(host) {
                    var appearancesIterator = appearances.makeAsyncIterator()
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    try #require(await appearancesIterator.next())
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    selection.tab = 1
                    try #require(await disappearancesIterator.next())
                    selection.tab = 0
                    try #require(await appearancesIterator.next())
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) == nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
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

    // As one logged on the watch, in History or by answering a notification is.
    @Test func anEntryHomeDidNotLogIsAskedAboutAndLogAnotherSavesWithoutAskingAgain() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let earlier = Date(timeIntervalSince1970: 1_797_345_720)
                let tapped = Date(timeIntervalSince1970: 1_797_349_320)
                let answered = Date(timeIntervalSince1970: 1_797_349_380)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(tapped).now.willReturn(answered)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                try await Container.migraineLogStore().append(MigraineEntry(start: earlier, kind: .migraine)).execute()
                let expectedTitle = "You logged a migraine at 2:42\u{202F}PM. Log another?"
                let expectedStarts = [earlier, answered]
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
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let dialog = try view.find(ViewType.ConfirmationDialog.self)
                        actualTitle = try dialog.title().string()
                        try dialog.find(button: "Log another").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) == nil,
                        timeout: .seconds(5)
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:43\u{202F}PM") }) != nil,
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

    @Test func aRepeatIsAskedAboutWithAnotherKindLoggedInBetweenWhoseUndoStillRunsOutOnTime() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let second = Date(timeIntervalSince1970: 1_797_349_380)
                let third = Date(timeIntervalSince1970: 1_797_349_440)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(second).now.willReturn(third)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                let expectedKinds: [PainKind] = [.migraine, .headache]
                var actualTitle: String?
                var actualUndoAfterCancel: Bool?
                var actualUndoAtNineSeconds: Bool?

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
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:42\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Log another kind of pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Headache logged at 3:43\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await homeClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await homeClock.advance(by: .seconds(4))
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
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
                        actualUndoAfterCancel = (try? view.find(button: "Undo")) != nil
                    }
                    await homeClock.advance(by: .seconds(5))
                    try await sut.inspection.inspect { view in
                        actualUndoAtNineSeconds = (try? view.find(button: "Undo")) != nil
                    }
                    await homeClock.advance(by: .seconds(1))
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) == nil,
                        timeout: .seconds(5)
                    )
                }
                let actual = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actualTitle == expectedTitle)
                #expect(actualUndoAfterCancel == true)
                #expect(actualUndoAtNineSeconds == true)
                #expect(actual.map(\.kind) == expectedKinds)
            }
        }
    }

    @Test func anEntryRemovedFromTheLogMeanwhileIsNotAskedAbout() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let earlier = Date(timeIntervalSince1970: 1_797_345_720)
                let tapped = Date(timeIntervalSince1970: 1_797_349_320)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(tapped)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                let removed = MigraineEntry(start: earlier, kind: .migraine)
                try await Container.migraineLogStore().append(removed).execute()
                let log = Container.migraineLogStore()
                let expectedStarts = [tapped]

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    try await log.remove(removed).execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:42\u{202F}PM") }) != nil,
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

    // 7,201 seconds before the tap, a second past the two hours.
    @Test func anEntryMoreThanTwoHoursOldIsNotAskedAbout() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let earlier = Date(timeIntervalSince1970: 1_797_342_119)
                let tapped = Date(timeIntervalSince1970: 1_797_349_320)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(tapped)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                try await Container.migraineLogStore().append(MigraineEntry(start: earlier, kind: .migraine)).execute()
                let expectedStarts = [earlier, tapped]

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
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:42\u{202F}PM") }) != nil,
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

    // Before the tap, and after it, as when the clock was set back or another device's runs ahead.
    @Test(arguments: [-7_200, 7_200] as [TimeInterval]) func anEntryExactlyTwoHoursFromTheTapIsAskedAbout(_ seconds: TimeInterval) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let tapped = Date(timeIntervalSince1970: 1_797_349_320)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(tapped)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                let logged = MigraineEntry(start: tapped.addingTimeInterval(seconds), kind: .migraine)
                try await Container.migraineLogStore().append(logged).execute()
                let expectedStarts = [logged.start]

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
                        until: (try? await inspection.inspect { view in _ = try view.find(ViewType.ConfirmationDialog.self) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        let dialog = try view.find(ViewType.ConfirmationDialog.self)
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

                #expect(actual.map(\.start) == expectedStarts)
            }
        }
    }

    @Test func theNewestOfTwoRepeatsIsTheOneNamed() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let older = Date(timeIntervalSince1970: 1_797_343_920)
                let newer = Date(timeIntervalSince1970: 1_797_345_720)
                let tapped = Date(timeIntervalSince1970: 1_797_349_320)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(tapped)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                let log = Container.migraineLogStore()
                try await log.append(MigraineEntry(start: newer, kind: .migraine)).execute()
                try await log.append(MigraineEntry(start: older, kind: .migraine)).execute()
                let expectedTitle = "You logged a migraine at 2:42\u{202F}PM. Log another?"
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

                #expect(actualTitle == expectedTitle)
            }
        }
    }

    @Test func thePanelAsksAboutAnEntryInTheLogOfTheKindPicked() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let earlier = Date(timeIntervalSince1970: 1_797_345_720)
                let tapped = Date(timeIntervalSince1970: 1_797_349_320)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(tapped)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                let log = Container.migraineLogStore()
                try await log.append(MigraineEntry(start: earlier, kind: .headache)).execute()
                let expectedTitle = "You logged a headache at 2:42\u{202F}PM. Log another?"
                let expectedStarts = [earlier]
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
                        try view.find(button: "Log another kind of pain").tap()
                    }
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Headache").tap()
                    }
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

    @Test func aLogThatCannotBeReadStillTakesTheEntry() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let tapped = Date(timeIntervalSince1970: 1_797_349_320)
                let saved = SingleValueSubject<MigraineEntry>()
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(tapped)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in
                        DeferredTask<[MigraineEntry]> { throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { entry in DeferredTask { try? saved.send(entry) }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:42\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let actual = try await saved.execute()

                #expect(actual.start == tapped)
                verify(migraineLog).append(.any).called(.once)
            }
        }
    }

    @Test func aSaveThatFailsAfterAFailedReadStillSaysSo() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let tapped = Date(timeIntervalSince1970: 1_797_349_320)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(tapped)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in
                        DeferredTask<[MigraineEntry]> { throw MigraineLogError.cannotFetch }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                given(migraineLog).holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                let words = "Your migraine wasn't saved. Tap the button to try again."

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
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                }

                verify(migraineLog).append(.any).called(.once)
            }
        }
    }

    // The read ignores its cancellation, so the save can't be waiting for it to end.
    @Test func aReadThatNeverAnswersSavesAfterOneSecondAndNotBefore() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let tapped = Date(timeIntervalSince1970: 1_797_349_320)
                let saved = SingleValueSubject<MigraineEntry>()
                let (parked, park) = AsyncStream.makeStream(of: CheckedContinuation<Void, Never>.self)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(tapped)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in
                        DeferredTask { () -> [MigraineEntry] in
                            await withCheckedContinuation { park.yield($0) }
                            return []
                        }.eraseToAnyUnitOfWork()
                    }
                    .append(.any).willProduce { entry in DeferredTask { try? saved.send(entry) }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                var actualSavedBeforeASecond: Bool?

                let sut = HomeView()
                // The poll below runs off the main actor, so it holds the inspection rather than the view.
                let inspection = sut.inspection
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    var parkedIterator = parked.makeAsyncIterator()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    let read = try #require(await parkedIterator.next())
                    try await wait(until: (try? await homeClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await homeClock.advance(by: .milliseconds(999))
                    // The view's next update, in which a save the wait ended early would have started.
                    try await sut.inspection.inspect { _ in }
                    actualSavedBeforeASecond = saved.isCompleted
                    await homeClock.advance(by: .milliseconds(1))
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:42\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                    read.resume()
                }

                #expect(actualSavedBeforeASecond == false)
                verify(migraineLog).append(.any).called(.once)
            }
        }
    }

    // The wall clock moves on after the tap, so an entry dated as the read ends would start later.
    @Test func tapsWhileTheLogIsReadLogOneEntryStartingAtTheFirst() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let first = Date(timeIntervalSince1970: 1_797_349_320)
                let later = Date(timeIntervalSince1970: 1_797_349_380)
                let saved = SingleValueSubject<MigraineEntry>()
                let reading = SingleValueSubject<Void>()
                let release = SingleValueSubject<Void>()
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(first).now.willReturn(later)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { () -> [MigraineEntry] in
                            try? reading.send()
                            try await release.execute()
                            return []
                        }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in DeferredTask { try? saved.send(entry) }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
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
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                var actualSecondTapRefused: Bool?
                var actualOtherKindRefused: Bool?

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
                    try await reading.execute()
                    try await sut.inspection.inspect { view in
                        actualSecondTapRefused = (try? view.find(button: "I have a migraine").tap()) == nil
                        actualOtherKindRefused = (try? view.find(button: "Log another kind of pain").tap()) == nil
                    }
                    try release.send()
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(text: "Migraine logged at 3:42\u{202F}PM") }) != nil,
                        timeout: .seconds(5)
                    )
                }
                let actual = try await saved.execute()

                #expect(actualSecondTapRefused == true)
                #expect(actualOtherKindRefused == true)
                #expect(actual.start == first)
                verify(migraineLog).append(.any).called(.once)
            }
        }
    }

    // The read answers with a repeat after the screen went away, which asks nothing and saves nothing more.
    @Test func leavingWhileTheLogIsReadSavesTheEntryOnceWithoutAsking() async throws {
        final class Presence: ObservableObject {
            @Published var isShown = true
        }
        struct Host: View {
            let screen: HomeView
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
                let earlier = Date(timeIntervalSince1970: 1_797_345_720)
                let tapped = Date(timeIntervalSince1970: 1_797_349_320)
                let saved = SingleValueSubject<MigraineEntry>()
                let copied = SingleValueSubject<MigraineEntry>()
                let (parked, park) = AsyncStream.makeStream(of: CheckedContinuation<Void, Never>.self)
                let (disappearances, disappeared) = AsyncStream.makeStream(of: Void.self)
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let clock = MockWallClock()
                given(clock).now.willReturn(tapped)
                let homeClock = TestClock()
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .entries(in: .any).willProduce { _ in DeferredTask { () -> [MigraineEntry] in
                            await withCheckedContinuation { park.yield($0) }
                            return [MigraineEntry(start: earlier, kind: .migraine)]
                        }.eraseToAnyUnitOfWork() }
                    .append(.any).willProduce { entry in DeferredTask { try? saved.send(entry) }.eraseToAnyUnitOfWork() }
                Container.migraineLogStore.register { migraineLog }
                // Not asked as the screen loads, so loading it doesn't read the log, and asked by the time the
                // entry is copied.
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in DeferredTask { try? copied.send(entry) }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(homeClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewRepeatInLogTests.\(UUID().uuidString)"))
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
                let presence = Presence()

                let sut = HomeView()
                let host = Host(screen: sut, presence: presence) { disappeared.yield() }
                try await ViewHosting.host(host) {
                    var parkedIterator = parked.makeAsyncIterator()
                    var disappearancesIterator = disappearances.makeAsyncIterator()
                    _ = try await started.execute()
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    let read = try #require(await parkedIterator.next())
                    presence.isShown = false
                    try #require(await disappearancesIterator.next())
                    read.resume()
                }
                try await wait(until: saved.isCompleted, timeout: .seconds(5))
                let actual = try await saved.execute()
                // No Undo was offered for it, so it is copied to Health once its save lands.
                try await wait(until: copied.isCompleted, timeout: .seconds(5))
                // A write to Health asked for before this job would have run by the time it does.
                try await Container.healthWriteQueue().enqueue { }
                let actualUnkept = Container.unkeptMigraines().contains(actual.id)

                #expect(actual.start == tapped)
                #expect(!actualUnkept)
                verify(migraineLog).append(.any).called(.once)
                verify(healthService).save(.any).called(.once)
            }
        }
    }

    @Test func theDialogGoingAwayEndsAQuestionAndNeverALookThroughTheLog() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .migraine)
        var looking = RepeatCheck.looking(for: entry)
        var asking = RepeatCheck.asking(about: entry)

        looking.asked = nil
        asking.asked = nil

        #expect(looking == .looking(for: entry))
        #expect(asking == .idle)
    }
}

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
import Synchronization
import Testing
import ViewInspector
import WeatherHistory
@testable import HomeFeature
@testable import PressureUnits

// Migraines logged, kept and undone, copied into Apple Health. As in HomeViewMigraineLogTests.swift,
// the barometer never yields a reading and the wall clock is a mock the test sets, the same time for
// every migraine. The Health service is a mock whose calls open gates the test waits on, since the
// screen never waits for them. Undo's time is kept by a TestClock the test advances once the screen
// sleeps on it (see HomeViewUndoTests.swift). See HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewHealthTests {
    // Undo could take it back until then, so Health gets nothing while Undo shows.
    @Test func aMigraineIsWrittenToHealthOnceUndosTimeRunsOutAndNotBefore() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                let saved = SingleValueSubject<MigraineEntry>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in DeferredTask { try? saved.send(entry) }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewHealthTests.\(UUID().uuidString)"))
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
                let words = "Migraine logged at 3:42\u{202F}PM"
                let expectedStart = now
                var actualBefore: Bool?
                var actual: MigraineEntry?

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
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    actualBefore = saved.isCompleted

                    await undoClock.advance(by: MigraineLogState.undoTime)
                    actual = try await saved.execute()
                }

                let logged = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()

                #expect(actualBefore == false)
                #expect(actual?.start == expectedStart)
                #expect(logged == [actual].compactMap { $0 })
                verify(healthService)
                    .requestAuthorization().called(.never)
                    .save(.any).called(.once)
            }
        }
    }

    // HealthKit's sheet would cover Undo, so the first migraine waits for Undo's time to run out
    // before the person is asked, and is written once they have answered.
    @Test func theFirstMigraineAsksForHealthAccessOnceUndosTimeRunsOutAndIsThenWritten() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                let saved = SingleValueSubject<MigraineEntry>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in DeferredTask { try? saved.send(entry) }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewHealthTests.\(UUID().uuidString)"))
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
                let words = "Migraine logged at 3:42\u{202F}PM"
                let expectedStart = now
                var actual: MigraineEntry?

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
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    // Loading the screen asked whether the person was asked, and so wrote nothing; nor has the
                    // migraine, with Undo showing.
                    verify(healthService)
                        .requestAuthorization().called(.never)
                        .save(.any).called(.never)

                    await undoClock.advance(by: MigraineLogState.undoTime)
                    actual = try await saved.execute()
                }

                #expect(actual?.start == expectedStart)
                verify(healthService)
                    .requestAuthorization().called(.once)
                    .save(.any).called(.once)
            }
        }
    }

    // The removal runs on Health's queue after every write asked for before it, so once it has run,
    // nothing the screen asked for earlier is still on its way.
    @Test func aMigraineUndoneWithinItsTimeIsNeverWrittenToHealthAndIsRemovedThere() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                let removed = SingleValueSubject<MigraineEntry>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                    .delete(.any).willProduce { entry in DeferredTask { try? removed.send(entry) }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewHealthTests.\(UUID().uuidString)"))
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
                let words = "Migraine logged at 3:42\u{202F}PM"
                let expectedStart = now
                var actual: MigraineEntry?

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
                    try await sut.inspection.inspect { view in
                        try view.find(button: "Undo").tap()
                    }
                    actual = try await removed.execute()
                    await undoClock.advance(by: MigraineLogState.undoTime)
                }

                #expect(actual?.start == expectedStart)
                verify(healthService).save(.any).called(.never)
            }
        }
    }

    // The second, of another kind so the button is on, takes Undo from the first, which is kept then;
    // the second once its own time runs out.
    @Test func aMigraineLoggedDuringAHeadachesUndoTimeLeavesBothWrittenToHealth() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                let saves = Mutex<[MigraineEntry]>([])
                let bothSaved = SingleValueSubject<Void>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            let count = saves.withLock { saves in
                                saves.append(entry)
                                return saves.count
                            }
                            if count == 2 { try? bothSaved.send() }
                        }
                        .eraseToAnyUnitOfWork()
                    }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewHealthTests.\(UUID().uuidString)"))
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
                let words = "Headache logged at 3:42\u{202F}PM"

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
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    // The second is kept, and its Undo shows, before its time is advanced.
                    try await wait(
                        until: (try? await Container.migraineLogStore()
                            .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                            .execute()
                            .count) == 2,
                        timeout: .seconds(5)
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))

                    await undoClock.advance(by: MigraineLogState.undoTime)
                    try await bothSaved.execute()
                }

                let expected = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                    .map(\.id)
                    .sorted { $0.uuidString < $1.uuidString }
                let actual = saves.withLock { $0 }.map(\.id).sorted { $0.uuidString < $1.uuidString }

                #expect(expected.count == 2)
                #expect(actual == expected)
            }
        }
    }

    // The first is kept while the person hasn't been asked, so it waits; when the second's time runs
    // out the person is asked, and their answer writes everything logged. A headache, then a migraine,
    // as the button is off for a second of its own kind while Undo shows.
    @Test func aHeadacheAndAMigraineLoggedBeforeThePersonWasAskedAreBothWrittenOnceTheyAnswer() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                let saves = Mutex<[MigraineEntry]>([])
                let bothSaved = SingleValueSubject<Void>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            let count = saves.withLock { saves in
                                saves.append(entry)
                                return saves.count
                            }
                            if count == 2 { try? bothSaved.send() }
                        }
                        .eraseToAnyUnitOfWork()
                    }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewHealthTests.\(UUID().uuidString)"))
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
                let words = "Headache logged at 3:42\u{202F}PM"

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
                        until: (try? await inspection.inspect { view in _ = try view.find(text: words) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await sut.inspection.inspect { view in
                        try view.find(button: "I have a migraine").tap()
                    }
                    // The second is kept, and its Undo shows, before its time is advanced.
                    try await wait(
                        until: (try? await Container.migraineLogStore()
                            .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                            .execute()
                            .count) == 2,
                        timeout: .seconds(5)
                    )
                    try await wait(
                        until: (try? await inspection.inspect { view in _ = try view.find(button: "Undo") }) != nil,
                        timeout: .seconds(5)
                    )
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))

                    await undoClock.advance(by: MigraineLogState.undoTime)
                    try await bothSaved.execute()
                }

                let expected = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                    .map(\.id)
                    .sorted { $0.uuidString < $1.uuidString }
                let actual = saves.withLock { $0 }.map(\.id).sorted { $0.uuidString < $1.uuidString }

                #expect(expected.count == 2)
                #expect(actual == expected)
                verify(healthService).requestAuthorization().called(.once)
            }
        }
    }

    // Migraines whose Undo time the app closing cut short, or logged while Health refused, reach it the
    // next time the screen loads.
    @Test func loadingTheScreenWritesEveryMigraineLoggedBeforeOnceThePersonLetsTheApp() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                let saves = Mutex<[MigraineEntry]>([])
                let allSaved = SingleValueSubject<Void>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            let count = saves.withLock { saves in
                                saves.append(entry)
                                return saves.count
                            }
                            if count == 3 { try? allSaved.send() }
                        }
                        .eraseToAnyUnitOfWork()
                    }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewHealthTests.\(UUID().uuidString)"))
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
                let logged = [
                    MigraineEntry(start: Date(timeIntervalSince1970: 1_797_090_120)),
                    MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920)),
                    MigraineEntry(start: Date(timeIntervalSince1970: 1_797_345_720))
                ]
                for entry in logged {
                    try await Container.migraineLogStore().append(entry).execute()
                }
                let expected = logged.map(\.id).sorted { $0.uuidString < $1.uuidString }

                let sut = HomeView()
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    try await allSaved.execute()
                }

                let actual = saves.withLock { $0 }.map(\.id).sorted { $0.uuidString < $1.uuidString }

                #expect(actual == expected)
                verify(healthService).requestAuthorization().called(.never)
            }
        }
    }

    @Test func loadingTheScreenBeforeThePersonWasAskedWritesNothingAndAsksNothing() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
                    .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewHealthTests.\(UUID().uuidString)"))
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
                try await Container.migraineLogStore()
                    .append(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920)))
                    .execute()

                let sut = HomeView()
                try await ViewHosting.host(
                    sut
                        .environment(\.locale, Locale(identifier: "en_US"))
                        .environment(\.timeZone, try #require(TimeZone(identifier: "UTC")))
                ) {
                    _ = try await started.execute()
                    // Health's writes run one at a time in order, so once a job put on the queue after the
                    // screen's has run, the screen's has too.
                    try await Container.healthWriteQueue().enqueue { }
                }

                verify(healthService)
                    .needsAuthorization().called(.once)
                    .requestAuthorization().called(.never)
                    .save(.any).called(.never)
            }
        }
    }

    @Test(arguments: [HealthServiceError.notAuthorized, .unavailable, .cannotSave])
    func aMigraineHealthRefusesStaysLoggedAndTheScreenSaysSo(_ failure: HealthServiceError) async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                let attempted = SingleValueSubject<Void>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in
                        DeferredTask {
                            try? attempted.send()
                            throw failure
                        }
                        .eraseToAnyUnitOfWork()
                    }
                Container.barometerService.register { barometerService }
                Container.pressureHistoryStore.register { MockPressureHistoryStore() }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.useProduction()
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewHealthTests.\(UUID().uuidString)"))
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
                let words = "Migraine logged at 3:42\u{202F}PM"
                let expectedStarts = [now]
                var actualWords: Bool?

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
                    try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
                    await undoClock.advance(by: MigraineLogState.undoTime)
                    try await attempted.execute()
                    try await sut.inspection.inspect { view in
                        actualWords = (try? view.find(text: words)) != nil
                    }
                }

                let actualStarts = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                    .map(\.start)

                #expect(actualStarts == expectedStarts)
                #expect(actualWords == true)
            }
        }
    }

    @Test func aMigraineTheLogCouldNotSaveIsNotWrittenToHealth() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                let migraineLog = MockMigraineLogStore()
                given(migraineLog)
                    .append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
                    .entries(in: .any).willProduce { _ in DeferredTask { [MigraineEntry]() }.eraseToAnyUnitOfWork() }
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
                Container.barometerService.register { barometerService }
                let historyStore = MockPressureHistoryStore()
                given(historyStore).revision.willReturn(0)
                given(historyStore).holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                Container.pressureHistoryStore.register { historyStore }
                Container.locationService.register { MockLocationService() }
                Container.weatherForecastService.register { MockWeatherForecastService() }
                Container.migraineLogStore.register { migraineLog }
                Container.healthService.register { healthService }
                Container.healthWriteQueue.useProduction()
                Container.unkeptMigraines.useProduction()
                Container.pendingHealthRemovals.useProduction()
                Container.lostMigraines.useProduction()
                Container.migraineLogClock.register { clock }
                Container.homeClock.register { AnyClock(undoClock) }
                Container.homeModel.useProduction()
                let defaults = try #require(UserDefaults(suiteName: "HomeViewHealthTests.\(UUID().uuidString)"))
                Container.homeDefaults.register { defaults }
                // The risk is worked out apart from what this test pins, so it never arrives.
                let riskService = MockMigraineRiskService()
                given(riskService).risks().willProduce { AsyncStream { $0.finish() } }
                Container.migraineRiskService.register { riskService }
                Container.dataKeySharing.register { MockDataKeySharing() }
                Container.hunchStore.useProduction()
                // A failed save may be a missing key: the stores are asked, and say no, so no pass of key sharing runs.
                given(migraineLog).holdsRecordsUnderMissingKeys().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                Container.storedWeatherReadings.useProduction()
                let unitPreference = MockPressureUnitPreference()
                given(unitPreference).unit.willReturn(.inchesOfMercury)
                Container.pressureUnitPreference.register { unitPreference }
                let mainKind = MockMainPainKindPreference()
                given(mainKind).kind.willReturn(.migraine)
                Container.mainPainKindPreference.register { mainKind }
                Container.announcementService.useProduction()
                let expectedWords = "Your migraine wasn't saved. Tap the button to try again."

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
                        until: (try? await inspection.inspect { view in _ = try view.find(text: expectedWords) }) != nil,
                        timeout: .seconds(5)
                    )
                    try await Container.healthWriteQueue().enqueue { }
                }

                verify(healthService).save(.any).called(.never)
            }
        }
    }
}

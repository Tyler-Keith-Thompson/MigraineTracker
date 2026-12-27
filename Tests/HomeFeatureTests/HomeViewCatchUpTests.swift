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

// A catch-up another screen queued, as History does when it shows, and the migraine Home logs. The
// catch-up is queued here on the shared Health queue with the app's record of migraines not kept,
// as History queues it, behind a noon save that holds the queue until the test releases it, and
// with a wall clock a minute later than Home's, so the migraine Home logs started before its
// cutoff. As in HomeViewHealthTests.swift, the barometer never yields a reading and the log is the
// real one in memory; Undo's time is a TestClock the test advances once the screen sleeps on it.
// See HomeViewTests.swift for withMainSerialExecutor.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct HomeViewCatchUpTests {
    @Test func aCatchUpAnotherScreenQueuedLeavesAMigraineLoggedOnHomeToItsUndo() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let laterClock = MockWallClock()
                given(laterClock).now.willReturn(now.addingTimeInterval(60))
                let undoClock = TestClock()
                let noon = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_336_000))
                let release = SingleValueSubject<Void>()
                let saves = Mutex<[Date]>([])
                let saved = SingleValueSubject<Void>()
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask {
                            if entry.id == noon.id {
                                try await release.execute()
                            }
                            saves.withLock { $0.append(entry.start) }
                            if entry.start == now {
                                try? saved.send()
                            }
                        }.eraseToAnyUnitOfWork()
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewCatchUpTests.\(UUID().uuidString)"))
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
                let queue = Container.healthWriteQueue()
                let record = Container.unkeptMigraines()
                // Kept on another screen, which recorded it as not kept before it saved it.
                record.insert(noon)
                HealthSync.save(
                    noon, to: healthService, records: HealthSyncRecords(unkept: record, removals: Container.pendingHealthRemovals()), on: queue
                )
                HealthSync.catchUp(
                    migraineLog: Container.migraineLogStore(), health: healthService, clock: laterClock,
                    records: HealthSyncRecords(unkept: record, removals: Container.pendingHealthRemovals()), on: queue
                )
                let words = "Migraine logged at 3:42\u{202F}PM"
                let expectedSavesBeforeUndoEnds = [noon.start]
                let expectedSaves = [noon.start, now]
                var actualSavesBeforeUndoEnds: [Date]?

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
                    try release.send()
                    // The catch-up queued behind the noon save has run once this later job does.
                    try await queue.enqueue { }
                    actualSavesBeforeUndoEnds = saves.withLock { $0 }

                    await undoClock.advance(by: MigraineLogState.undoTime)
                    try await saved.execute()
                }
                // Another save of it asked for before this job would have run by the time it does.
                try await queue.enqueue { }

                let actualSaves = saves.withLock { $0 }
                #expect(actualSavesBeforeUndoEnds == expectedSavesBeforeUndoEnds)
                #expect(actualSaves == expectedSaves)
            }
        }
    }

    // Undo goes with the screen, so the migraine it was offered for is kept and copied to Health at
    // once, with no catch-up after.
    @Test func aMigraineWhoseUndoHomeLeftDuringGoesToHealthAtOnce() async throws {
        try await withMainSerialExecutor {
            try await withTestContainer {
                let started = SingleValueSubject<PressureReadings.Continuation>()
                let barometerService = MockBarometerService()
                given(barometerService).readings().willReturn(PressureReadings { try? started.send($0) })
                let now = Date(timeIntervalSince1970: 1_797_349_320)
                let clock = MockWallClock()
                given(clock).now.willReturn(now)
                let undoClock = TestClock()
                let saves = Mutex<[Date]>([])
                let healthService = MockHealthService()
                given(healthService)
                    .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                    .save(.any).willProduce { entry in
                        DeferredTask { saves.withLock { $0.append(entry.start) } }.eraseToAnyUnitOfWork()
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
                let defaults = try #require(UserDefaults(suiteName: "HomeViewCatchUpTests.\(UUID().uuidString)"))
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
                let queue = Container.healthWriteQueue()
                let record = Container.unkeptMigraines()
                let words = "Migraine logged at 3:42\u{202F}PM"
                let expectedSaves = [now]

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
                }
                let logged = try await Container.migraineLogStore()
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                let entry = try #require(logged.first)
                // Hosting ends by taking the screen out of its window, which SwiftUI tells it of soon
                // after; the save it queues then takes the migraine out of the record as it runs.
                try await wait(until: !record.contains(entry.id), timeout: .seconds(5))

                try await queue.enqueue { }
                let actualSaves = saves.withLock { $0 }
                #expect(actualSaves == expectedSaves)
                verify(healthService).save(.any).called(.once)
            }
        }
    }
}

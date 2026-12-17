import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Mockable
import Synchronization
import Testing
@testable import MigraineLogging

// The app's record of the migraines not kept yet, as the work each state waits on keeps it. The log
// is the real one in memory where it saves and removes, and a mock where it must fail or wait; a mock
// that must see the record while it works notes what it holds then. Health is a mock, and a job on
// the queue is shown to have run by awaiting a later one. Undo's time is a TestClock the test
// advances once something sleeps on it.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogStateRecordTests {
    @Test func aSaveRecordsTheEntryAsNotKeptBeforeTheLogHoldsItAndLeavesItThereOnceLogged() async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        let recordedWhileSaving = Mutex<Bool?>(nil)
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { entry in
            DeferredTask { recordedWhileSaving.withLock { $0 = record.contains(entry.id) } }.eraseToAnyUnitOfWork()
        }
        let expectedState = MigraineLogState.logged(entry)

        let actual = await MigraineLogState.saving(entry)
            .outcome(log: log, health: MockHealthService(), unkept: record, queue: SerialTaskQueue(), undoClock: AnyClock(TestClock()))

        let actualRecordedWhileSaving = recordedWhileSaving.withLock { $0 }
        #expect(actual == expectedState)
        #expect(actualRecordedWhileSaving == true)
        #expect(record.contains(entry.id))
    }

    @Test func aSaveTheLogRefusesTakesTheEntryOutOfTheRecord() async throws {
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { _ in
            DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork()
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        let expectedState = MigraineLogState.failed

        let actual = await MigraineLogState.saving(entry)
            .outcome(log: log, health: MockHealthService(), unkept: record, queue: SerialTaskQueue(), undoClock: AnyClock(TestClock()))

        #expect(actual == expectedState)
        #expect(!record.contains(entry.id))
    }

    @Test func aSaveFailingWithAnErrorOfAnotherKindTakesTheEntryOutOfTheRecord() async throws {
        struct Unexpected: Error {}
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { _ in
            DeferredTask { throw Unexpected() }.eraseToAnyUnitOfWork()
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        let expectedState = MigraineLogState.failed

        let actual = await MigraineLogState.saving(entry)
            .outcome(log: log, health: MockHealthService(), unkept: record, queue: SerialTaskQueue(), undoClock: AnyClock(TestClock()))

        #expect(actual == expectedState)
        #expect(!record.contains(entry.id))
    }

    // A screen that went away mid-save writes nothing after it, so no Undo is offered.
    @Test func aSaveWhoseScreenWentAwayKeepsTheEntryInTheLogAndTakesItOutOfTheRecord() async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let appending = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let appended = Mutex<[MigraineEntry]>([])
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { entry in
            DeferredTask {
                try? appending.send()
                try await release.execute()
                appended.withLock { $0.append(entry) }
            }.eraseToAnyUnitOfWork()
        }
        let record = UnkeptMigraines()
        let expectedAppended = [entry]
        let sut = Task {
            await MigraineLogState.saving(entry)
                .outcome(log: log, health: MockHealthService(), unkept: record, queue: SerialTaskQueue(), undoClock: AnyClock(TestClock()))
        }
        try await appending.execute()

        sut.cancel()
        try release.send()
        _ = await sut.value

        let actualAppended = appended.withLock { $0 }
        #expect(actualAppended == expectedAppended)
        #expect(!record.contains(entry.id))
    }

    // Left in the record while the removal runs, so no catch-up copies what Undo is taking back.
    @Test func undoLeavesTheEntryInTheRecordUntilTheLogNoLongerHoldsIt() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let store = Container.migraineLogStore()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            try await store.append(entry).execute()
            let record = UnkeptMigraines()
            record.insert(entry)
            let recordedWhileRemoving = Mutex<Bool?>(nil)
            let log = MockMigraineLogStore()
            given(log).remove(.any).willProduce { entry in
                DeferredTask {
                    recordedWhileRemoving.withLock { $0 = record.contains(entry.id) }
                    try await store.remove(entry).execute()
                }.eraseToAnyUnitOfWork()
            }
            let health = MockHealthService()
            given(health).delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
            let queue = SerialTaskQueue()
            let expectedState = MigraineLogState.removed

            let actual = await MigraineLogState.removing(entry)
                .outcome(log: log, health: health, unkept: record, queue: queue, undoClock: AnyClock(TestClock()))

            try await queue.enqueue { }
            let actualRecordedWhileRemoving = recordedWhileRemoving.withLock { $0 }
            #expect(actual == expectedState)
            #expect(actualRecordedWhileRemoving == true)
            #expect(!record.contains(entry.id))
        }
    }

    @Test func undoOfAnEntryTheLogNoLongerHoldsTakesItOutOfTheRecord() async throws {
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in
            DeferredTask { throw MigraineLogError.entryNotFound }.eraseToAnyUnitOfWork()
        }
        let health = MockHealthService()
        given(health).delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)
        let queue = SerialTaskQueue()
        let expectedState = MigraineLogState.removed

        let actual = await MigraineLogState.removing(entry)
            .outcome(log: log, health: health, unkept: record, queue: queue, undoClock: AnyClock(TestClock()))

        try await queue.enqueue { }
        #expect(actual == expectedState)
        #expect(!record.contains(entry.id))
    }

    // Undo is gone and the log still holds it, so it is kept, and the next catch-up copies it.
    @Test func undoTheLogFailsTakesTheEntryOutOfTheRecord() async throws {
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in
            DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork()
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)
        let expectedState = MigraineLogState.notRemoved

        let actual = await MigraineLogState.removing(entry)
            .outcome(log: log, health: MockHealthService(), unkept: record, queue: SerialTaskQueue(), undoClock: AnyClock(TestClock()))

        #expect(actual == expectedState)
        #expect(!record.contains(entry.id))
    }

    @Test func undoFailingWithAnErrorOfAnotherKindTakesTheEntryOutOfTheRecord() async throws {
        struct Unexpected: Error {}
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in
            DeferredTask { throw Unexpected() }.eraseToAnyUnitOfWork()
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)
        let expectedState = MigraineLogState.notRemoved

        let actual = await MigraineLogState.removing(entry)
            .outcome(log: log, health: MockHealthService(), unkept: record, queue: SerialTaskQueue(), undoClock: AnyClock(TestClock()))

        #expect(actual == expectedState)
        #expect(!record.contains(entry.id))
    }

    // Undo can't be tapped on a screen that is gone, so the next catch-up copies each to Health.
    @Test func aScreenGoingAwayTakesTheMigraineItWasSavingOfferingUndoForOrKeepingOutOfTheRecord() {
        let saving = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let logged = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_380))
        let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_440))
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_500))
        let record = UnkeptMigraines()
        for entry in [saving, logged, kept, other] {
            record.insert(entry)
        }

        MigraineLogState.saving(saving).release(from: record)
        MigraineLogState.logged(logged).release(from: record)
        MigraineLogState.kept(kept).release(from: record)

        #expect(!record.contains(saving.id))
        #expect(!record.contains(logged.id))
        #expect(!record.contains(kept.id))
        #expect(record.contains(other.id))
    }

    // The removal still running takes it out once the log no longer holds it.
    @Test func aScreenGoingAwayDuringUndosRemovalLeavesTheMigraineInTheRecord() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)

        MigraineLogState.removing(entry).release(from: record)

        #expect(record.contains(entry.id))
    }

    // History's catch-up waits behind a slow write to Health while Home logs a migraine: the record
    // is the app's, so the catch-up leaves Home's migraine to its Undo, and Health gets it once
    // Undo's time runs out.
    @Test func aCatchUpQueuedOnOneScreenLeavesOutAMigraineAnotherScreenOffersUndoFor() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let log = Container.migraineLogStore()
            let earlier = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
            try await log.append(earlier).execute()
            let logged = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let clock = MockWallClock()
            given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_380))
            let saves = Mutex<[MigraineEntry]>([])
            let health = MockHealthService()
            given(health)
                .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
                .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
            let record = UnkeptMigraines()
            let queue = SerialTaskQueue()
            let release = SingleValueSubject<Void>()
            queue.enqueueWithoutWaiting { try? await release.execute() }
            let undoClock = TestClock()
            let expectedSaved = MigraineLogState.logged(logged)
            let expectedBeforeUndoEnds = [earlier]
            let expectedAfterUndoEnds = [earlier, logged]

            HealthSync.catchUp(migraineLog: log, health: health, clock: clock, unkept: record, on: queue)
            let saved = await MigraineLogState.saving(logged)
                .outcome(log: log, health: health, unkept: record, queue: queue, undoClock: AnyClock(undoClock))
            try release.send()
            try await queue.enqueue { }
            let actualBeforeUndoEnds = saves.withLock { $0 }
            let undo = Task {
                await MigraineLogState.logged(logged)
                    .outcome(log: log, health: health, unkept: record, queue: queue, undoClock: AnyClock(undoClock))
            }
            try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
            await undoClock.advance(by: .seconds(10))
            let kept = try #require(await undo.value)
            _ = await kept.outcome(log: log, health: health, unkept: record, queue: queue, undoClock: AnyClock(undoClock))
            try await queue.enqueue { }

            let actualAfterUndoEnds = saves.withLock { $0 }
            #expect(saved == expectedSaved)
            #expect(actualBeforeUndoEnds == expectedBeforeUndoEnds)
            #expect(actualAfterUndoEnds == expectedAfterUndoEnds)
        }
    }
}

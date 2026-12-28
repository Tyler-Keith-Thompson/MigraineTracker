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
            .outcome(
                log: log, health: MockHealthService(),
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()),
                queue: SerialTaskQueue(), undoClock: AnyClock(TestClock())
            )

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
        let expectedState = MigraineLogState.failed(entry)

        let actual = await MigraineLogState.saving(entry)
            .outcome(
                log: log, health: MockHealthService(),
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()),
                queue: SerialTaskQueue(), undoClock: AnyClock(TestClock())
            )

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
        let expectedState = MigraineLogState.failed(entry)

        let actual = await MigraineLogState.saving(entry)
            .outcome(
                log: log, health: MockHealthService(),
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()),
                queue: SerialTaskQueue(), undoClock: AnyClock(TestClock())
            )

        #expect(actual == expectedState)
        #expect(!record.contains(entry.id))
    }

    // A screen that went away mid-save shows nothing after it, so no Undo is offered: it abandons
    // the save's end, which keeps the migraine and copies it to Health.
    @Test func aSaveWhoseScreenWentAwayKeepsTheEntryAndIsCopiedToHealthOnceItsAppendSucceeds() async throws {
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
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let record = UnkeptMigraines()
        let queue = SerialTaskQueue()
        let expectedAppended = [entry]
        let expectedSaves = [entry]
        let saving = MigraineLogState.saving(entry)
        let sut = Task {
            await saving.outcome(
                log: log, health: health,
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: AnyClock(TestClock())
            )
        }
        try await appending.execute()

        let shownOnReturn = saving.leave(health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue)
        sut.cancel()
        try await queue.enqueue { }
        let savesBeforeAppended = saves.withLock { $0 }
        try release.send()
        let result = try #require(await sut.value)
        result.abandon(
            health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), lost: LostMigraines(), queue: queue
        )
        try await queue.enqueue { }

        let actualAppended = appended.withLock { $0 }
        let actualSaves = saves.withLock { $0 }
        #expect(shownOnReturn == .ready)
        #expect(savesBeforeAppended.isEmpty)
        #expect(actualAppended == expectedAppended)
        #expect(actualSaves == expectedSaves)
        #expect(!record.contains(entry.id))
    }

    @Test func aSaveWhoseScreenWentAwayIsNotCopiedToHealthWhenItsAppendFails() async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let appending = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { _ in
            DeferredTask {
                try? appending.send()
                try await release.execute()
                throw MigraineLogError.cannotSave
            }.eraseToAnyUnitOfWork()
        }
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let record = UnkeptMigraines()
        let queue = SerialTaskQueue()
        let saving = MigraineLogState.saving(entry)
        let sut = Task {
            await saving.outcome(
                log: log, health: health,
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: AnyClock(TestClock())
            )
        }
        try await appending.execute()

        _ = saving.leave(health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue)
        sut.cancel()
        try release.send()
        let result = try #require(await sut.value)
        result.abandon(
            health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), lost: LostMigraines(), queue: queue
        )
        try await queue.enqueue { }

        #expect(result == .failed(entry))
        #expect(!record.contains(entry.id))
        verify(health)
            .needsAuthorization().called(.never)
            .save(.any).called(.never)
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
            let expectedState = MigraineLogState.removed(entry)

            let actual = await MigraineLogState.removing(entry)
                .outcome(
                    log: log, health: health,
                    records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: AnyClock(TestClock())
                )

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
        let expectedState = MigraineLogState.removed(entry)

        let actual = await MigraineLogState.removing(entry)
            .outcome(
                log: log, health: health,
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: AnyClock(TestClock())
            )

        try await queue.enqueue { }
        #expect(actual == expectedState)
        #expect(!record.contains(entry.id))
    }

    // Undo is gone and the log still holds it, so it is kept, and copied to Health at once, by the job
    // that takes it out of the record, rather than at a catch-up a screen away.
    @Test func undoTheLogFailsKeepsTheEntryAndCopiesItToHealthOnce() async throws {
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in
            DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork()
        }
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)
        let queue = SerialTaskQueue()
        let expectedState = MigraineLogState.notRemoved(entry)
        let expectedSaves = [entry]

        let actual = await MigraineLogState.removing(entry)
            .outcome(
                log: log, health: health,
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: AnyClock(TestClock())
            )

        try await queue.enqueue { }
        let actualSaves = saves.withLock { $0 }
        #expect(actual == expectedState)
        #expect(actualSaves == expectedSaves)
        #expect(!record.contains(entry.id))
        verify(health).delete(.any).called(.never)
    }

    @Test func undoFailingWithAnErrorOfAnotherKindKeepsTheEntryAndCopiesItToHealthOnce() async throws {
        struct Unexpected: Error {}
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in
            DeferredTask { throw Unexpected() }.eraseToAnyUnitOfWork()
        }
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)
        let queue = SerialTaskQueue()
        let expectedState = MigraineLogState.notRemoved(entry)
        let expectedSaves = [entry]

        let actual = await MigraineLogState.removing(entry)
            .outcome(
                log: log, health: health,
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: AnyClock(TestClock())
            )

        try await queue.enqueue { }
        let actualSaves = saves.withLock { $0 }
        #expect(actual == expectedState)
        #expect(actualSaves == expectedSaves)
        #expect(!record.contains(entry.id))
        verify(health).delete(.any).called(.never)
    }

    // Undo can't be tapped on a screen that is gone, so each is kept and copied to Health at once,
    // and the screen comes back ready.
    @Test func aScreenGoingAwayCopiesTheMigraineItOfferedUndoForOrKeptToHealthAndComesBackReady() async throws {
        let logged = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_380))
        let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_440))
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_500))
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let record = UnkeptMigraines()
        for entry in [logged, kept, other] {
            record.insert(entry)
        }
        let queue = SerialTaskQueue()
        let expectedSaves = [logged, kept]

        let actualLogged = MigraineLogState.logged(logged).leave(
            health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue
        )
        let actualKept = MigraineLogState.kept(kept).leave(
            health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue
        )

        try await queue.enqueue { }
        let actualSaves = saves.withLock { $0 }
        #expect(actualLogged == .ready)
        #expect(actualKept == .ready)
        #expect(actualSaves == expectedSaves)
        #expect(!record.contains(logged.id))
        #expect(!record.contains(kept.id))
        #expect(record.contains(other.id))
        verify(health).requestAuthorization().called(.never)
    }

    // The removal still running takes it out once the log no longer holds it. A screen that came back to
    // the removal would start it a second time, and tell of it beside the app's card.
    @Test func aScreenGoingAwayDuringUndosRemovalLeavesTheMigraineInTheRecordAndComesBackReady() async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)
        let health = MockHealthService()
        let queue = SerialTaskQueue()
        let removing = MigraineLogState.removing(entry)

        let actual = removing.leave(health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue)

        try await queue.enqueue { }
        #expect(actual == .ready)
        #expect(record.contains(entry.id))
        verify(health).save(.any).called(.never)
    }

    // A save under way is left to its own task, whose end the screen abandons.
    @Test(arguments: [
        MigraineLogState.ready, .saving(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))),
        .removed(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))),
        .notRemoved(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))),
        .failed(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320)))
    ])
    func aScreenGoingAwayInAnyOtherStateComesBackReadyAndWritesNothing(state: MigraineLogState) async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)
        let health = MockHealthService()
        let queue = SerialTaskQueue()

        let actual = state.leave(health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue)

        try await queue.enqueue { }
        #expect(actual == .ready)
        #expect(record.contains(entry.id))
        verify(health)
            .needsAuthorization().called(.never)
            .save(.any).called(.never)
    }

    // Only a save's end holds a migraine nobody else keeps: Undo's time running out and a removal's
    // end are let go of by whatever moved the screen on.
    @Test(arguments: [
        MigraineLogState.ready, .saving(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))),
        .kept(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))),
        .removing(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))),
        .removed(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))),
        .notRemoved(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))),
        .failed(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320)))
    ])
    func abandoningAnEndOtherThanASavesWritesNothing(state: MigraineLogState) async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)
        let health = MockHealthService()
        let queue = SerialTaskQueue()

        state.abandon(
            health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), lost: LostMigraines(), queue: queue
        )

        try await queue.enqueue { }
        #expect(record.contains(entry.id))
        verify(health)
            .needsAuthorization().called(.never)
            .save(.any).called(.never)
    }

    // Whatever the screen was doing when it went away, the work it left ends with the migraine out
    // of the record, each kept one copied to Health once and none other copied.
    @Test func noPathLeavesAMigraineInTheRecordOnceItsScreenGoesAway() async throws {
        let savingThenLogged = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let savingThenFailed = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_380))
        let logged = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_440))
        let keptAndCopied = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_500))
        let keptNotYetCopied = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_560))
        let removing = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_620))
        let log = MockMigraineLogStore()
        given(log)
            .append(.any).willProduce { entry in
                DeferredTask {
                    if entry.id == savingThenFailed.id {
                        throw MigraineLogError.cannotSave
                    }
                }.eraseToAnyUnitOfWork()
            }
            .remove(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let record = UnkeptMigraines()
        for entry in [logged, keptAndCopied, keptNotYetCopied, removing] {
            record.insert(entry)
        }
        let queue = SerialTaskQueue()
        let undoClock = AnyClock(TestClock())
        let all = [savingThenLogged, savingThenFailed, logged, keptAndCopied, keptNotYetCopied, removing]
        let expectedSaves = [logged, keptNotYetCopied, keptAndCopied, savingThenLogged].map(\.id).sorted { $0.uuidString < $1.uuidString }

        _ = await MigraineLogState.kept(keptAndCopied).outcome(
            log: log, health: health,
            records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: undoClock
        )
        for state: MigraineLogState in [.logged(logged), .kept(keptAndCopied), .kept(keptNotYetCopied)] {
            _ = state.leave(health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue)
        }
        for state: MigraineLogState in [.saving(savingThenLogged), .saving(savingThenFailed), .removing(removing)] {
            _ = state.leave(health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue)
            let result = await state.outcome(
                log: log, health: health,
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: undoClock
            )
            result?.abandon(
                health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), lost: LostMigraines(), queue: queue
            )
        }
        try await queue.enqueue { }

        let actualSaves = saves.withLock { $0 }.map(\.id).sorted { $0.uuidString < $1.uuidString }
        let actualRecorded = all.filter { record.contains($0.id) }
        #expect(actualRecorded.isEmpty)
        #expect(actualSaves == expectedSaves)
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

            HealthSync.catchUp(
                migraineLog: log, health: health, clock: clock,
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
            )
            let saved = await MigraineLogState.saving(logged)
                .outcome(
                    log: log, health: health,
                    records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: AnyClock(undoClock)
                )
            try release.send()
            try await queue.enqueue { }
            let actualBeforeUndoEnds = saves.withLock { $0 }
            let undo = Task {
                await MigraineLogState.logged(logged)
                    .outcome(
                        log: log, health: health,
                        records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: AnyClock(undoClock)
                    )
            }
            try await wait(until: (try? await undoClock.checkSuspension()) == nil, timeout: .seconds(5))
            await undoClock.advance(by: .seconds(10))
            let kept = try #require(await undo.value)
            _ = await kept.outcome(
                log: log, health: health,
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: AnyClock(undoClock)
            )
            try await queue.enqueue { }

            let actualAfterUndoEnds = saves.withLock { $0 }
            #expect(saved == expectedSaved)
            #expect(actualBeforeUndoEnds == expectedBeforeUndoEnds)
            #expect(actualAfterUndoEnds == expectedAfterUndoEnds)
        }
    }
}

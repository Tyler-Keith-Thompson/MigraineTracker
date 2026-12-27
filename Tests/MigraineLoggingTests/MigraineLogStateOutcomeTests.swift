import Afluent
import AfluentTesting
import Clocks
import DependencyInjection
import Foundation
import HealthService
import MigraineLog
import Mockable
import Testing
@testable import MigraineLogging

// The work each state waits on, with the log the real one in memory where it saves and removes, and
// a mock where it must fail. Health is a mock whose writes open a gate, since they are jobs on the
// queue nothing waits for; a job that must not write is shown not to by awaiting a later job on the
// same queue, which runs only after it. Undo's time is a TestClock the test advances once something
// sleeps on it: `checkSuspension()` throws while something does, and `wait` polls on the real clock.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogStateOutcomeTests {
    @Test func aSaveKeepsTheEntryInTheLogAndEndsLogged() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let log = Container.migraineLogStore()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let expectedState = MigraineLogState.logged(entry)
            let expectedEntries = [entry]

            let actual = await MigraineLogState.saving(entry)
                .outcome(
                    log: log, health: MockHealthService(),
                    records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()),
                    queue: SerialTaskQueue(), undoClock: AnyClock(TestClock())
                )

            let actualEntries = try await log.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expectedState)
            #expect(actualEntries == expectedEntries)
        }
    }

    @Test func aSaveTheLogRefusesEndsFailedAndWritesNothingToHealth() async throws {
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { _ in
            DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork()
        }
        let health = MockHealthService()
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let expectedState = MigraineLogState.failed(entry)

        let actual = await MigraineLogState.saving(entry)
            .outcome(
                log: log, health: health,
                records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()),
                queue: SerialTaskQueue(), undoClock: AnyClock(TestClock())
            )

        #expect(actual == expectedState)
        verify(health).save(.any).called(.never)
    }

    @Test func aSaveFailingWithAnErrorOfAnotherKindEndsFailed() async throws {
        struct Unexpected: Error {}
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { _ in
            DeferredTask { throw Unexpected() }.eraseToAnyUnitOfWork()
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let expectedState = MigraineLogState.failed(entry)

        let actual = await MigraineLogState.saving(entry)
            .outcome(
                log: log, health: MockHealthService(),
                records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()),
                queue: SerialTaskQueue(), undoClock: AnyClock(TestClock())
            )

        #expect(actual == expectedState)
    }

    @Test func undoOfferedEndsKeptOnceItsTenSecondsRunOutAndNotBefore() async throws {
        let clock = TestClock()
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let health = MockHealthService()
        let expectedState = MigraineLogState.kept(entry)
        let sut = Task {
            await MigraineLogState.logged(entry)
                .outcome(
                    log: MockMigraineLogStore(), health: health,
                    records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()),
                    queue: SerialTaskQueue(), undoClock: AnyClock(clock)
                )
        }
        try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))

        await clock.advance(by: .seconds(9))
        let actualStillSleeping = (try? await clock.checkSuspension()) == nil
        await clock.advance(by: .seconds(1))
        let actual = await sut.value

        #expect(actualStillSleeping)
        #expect(actual == expectedState)
        verify(health).save(.any).called(.never)
    }

    @Test func undoCancelledBeforeItsTimeRunsOutEndsInNothing() async throws {
        let clock = TestClock()
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let sut = Task {
            await MigraineLogState.logged(entry)
                .outcome(
                    log: MockMigraineLogStore(), health: MockHealthService(),
                    records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()),
                    queue: SerialTaskQueue(), undoClock: AnyClock(clock)
                )
        }
        try await wait(until: (try? await clock.checkSuspension()) == nil, timeout: .seconds(5))

        sut.cancel()
        let actual = await sut.value

        #expect(actual == nil)
    }

    @Test func undoRemovesTheEntryFromTheLogAndFromHealthAndEndsRemoved() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let log = Container.migraineLogStore()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
            let queue = SerialTaskQueue()
            try await log.append(entry).execute()
            let deleted = SingleValueSubject<MigraineEntry>()
            let health = MockHealthService()
            given(health).delete(.any).willProduce { entry in
                DeferredTask { try? deleted.send(entry) }.eraseToAnyUnitOfWork()
            }
            let expectedState = MigraineLogState.removed(entry)
            let expectedEntries: [MigraineEntry] = []
            let expectedDeleted = entry

            let actual = await MigraineLogState.removing(entry)
                .outcome(
                    log: log, health: health,
                    records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()),
                    queue: queue, undoClock: AnyClock(TestClock())
                )

            try await queue.enqueue { }
            let actualDeleted = try await deleted.execute()
            let actualEntries = try await log.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expectedState)
            #expect(actualEntries == expectedEntries)
            #expect(actualDeleted == expectedDeleted)
        }
    }

    // What Undo asked for: the log no longer holds it, whoever removed it first.
    @Test func undoOfAnEntryTheLogNoLongerHoldsEndsRemovedAndRemovesItFromHealth() async throws {
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in
            DeferredTask { throw MigraineLogError.entryNotFound }.eraseToAnyUnitOfWork()
        }
        let deleted = SingleValueSubject<MigraineEntry>()
        let health = MockHealthService()
        given(health).delete(.any).willProduce { entry in
            DeferredTask { try? deleted.send(entry) }.eraseToAnyUnitOfWork()
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let queue = SerialTaskQueue()
        let expectedState = MigraineLogState.removed(entry)
        let expectedDeleted = entry

        let actual = await MigraineLogState.removing(entry)
            .outcome(
                log: log, health: health,
                records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()),
                queue: queue, undoClock: AnyClock(TestClock())
            )

        try await queue.enqueue { }
        let actualDeleted = try await deleted.execute()
        #expect(actual == expectedState)
        #expect(actualDeleted == expectedDeleted)
    }

    @Test func undoTheLogFailsEndsNotRemovedAndLeavesHealthAlone() async throws {
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in
            DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork()
        }
        let health = MockHealthService()
        let queue = SerialTaskQueue()
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let expectedState = MigraineLogState.notRemoved(entry)

        let actual = await MigraineLogState.removing(entry)
            .outcome(
                log: log, health: health,
                records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()),
                queue: queue, undoClock: AnyClock(TestClock())
            )

        try await queue.enqueue { }
        #expect(actual == expectedState)
        verify(health).delete(.any).called(.never)
    }

    @Test func undoFailingWithAnErrorOfAnotherKindEndsNotRemoved() async throws {
        struct Unexpected: Error {}
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in
            DeferredTask { throw Unexpected() }.eraseToAnyUnitOfWork()
        }
        let health = MockHealthService()
        let queue = SerialTaskQueue()
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let expectedState = MigraineLogState.notRemoved(entry)

        let actual = await MigraineLogState.removing(entry)
            .outcome(
                log: log, health: health,
                records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()),
                queue: queue, undoClock: AnyClock(TestClock())
            )

        try await queue.enqueue { }
        #expect(actual == expectedState)
        verify(health).delete(.any).called(.never)
    }

    @Test func aKeptEntryIsCopiedToHealthAndEndsInNothing() async throws {
        let saved = SingleValueSubject<MigraineEntry>()
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { try? saved.send(entry) }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let queue = SerialTaskQueue()
        let record = UnkeptMigraines()
        record.insert(entry)
        let expectedSaved = entry

        let actual = await MigraineLogState.kept(entry)
            .outcome(
                log: MockMigraineLogStore(), health: health,
                records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), queue: queue, undoClock: AnyClock(TestClock())
            )

        try await queue.enqueue { }
        let actualSaved = try await saved.execute()
        #expect(actual == nil)
        #expect(actualSaved == expectedSaved)
    }

    @Test(arguments: [
        MigraineLogState.ready,
        .removed(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))),
        .notRemoved(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))),
        .failed(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320)))
    ])
    func aStateThatWaitsOnNothingEndsInNothingAndWritesNothing(state: MigraineLogState) async throws {
        let log = MockMigraineLogStore()
        let health = MockHealthService()
        let queue = SerialTaskQueue()

        let actual = await state.outcome(
            log: log, health: health,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), queue: queue, undoClock: AnyClock(TestClock())
        )

        try await queue.enqueue { }
        #expect(actual == nil)
        verify(log)
            .append(.any).called(.never)
            .remove(.any).called(.never)
        verify(health)
            .needsAuthorization().called(.never)
            .save(.any).called(.never)
            .delete(.any).called(.never)
    }
}

import Afluent
import AfluentTesting
import Clocks
import Foundation
import HealthService
import MigraineLog
import Mockable
import Observation
import Synchronization
import Testing
@testable import MigraineLogging

// An entry whose save ends after the screen that logged it went away. The save is held behind a
// subject the test sends, so the screen leaves while it runs; what it ends in is abandoned as
// HomeView and MigraineAddition abandon it.
@Suite(.timeLimit(.minutes(1)))
struct LostMigrainesTests {
    @Test func aSaveThatFailsAfterTheScreenLeftIsLost() async throws {
        let ended = SingleValueSubject<Void>()
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { _ in
            DeferredTask {
                try await ended.execute()
                throw MigraineLogError.cannotSave
            }.eraseToAnyUnitOfWork()
        }
        let health = MockHealthService()
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .headache)
        let unkept = UnkeptMigraines()
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()
        let saving = MigraineLogState.saving(entry)
        let sut = LostMigraines()
        let expected = [LostMigraine(entry: entry, standing: .notSaved)]

        async let outcome = saving.outcome(
            log: log, health: health, records: HealthSyncRecords(unkept: unkept, removals: removals), queue: queue, undoClock: AnyClock(TestClock())
        )
        _ = saving.leave(health: health, records: HealthSyncRecords(unkept: unkept, removals: removals), queue: queue)
        try ended.send()
        await outcome?.abandon(health: health, records: HealthSyncRecords(unkept: unkept, removals: removals), lost: sut, queue: queue)

        #expect(sut.entries == expected)
    }

    @Test func aSaveThatWorksAfterTheScreenLeftIsNotLost() async throws {
        let ended = SingleValueSubject<Void>()
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { _ in DeferredTask { try await ended.execute() }.eraseToAnyUnitOfWork() }
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let unkept = UnkeptMigraines()
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()
        let saving = MigraineLogState.saving(entry)
        let sut = LostMigraines()

        async let outcome = saving.outcome(
            log: log, health: health, records: HealthSyncRecords(unkept: unkept, removals: removals), queue: queue, undoClock: AnyClock(TestClock())
        )
        _ = saving.leave(health: health, records: HealthSyncRecords(unkept: unkept, removals: removals), queue: queue)
        try ended.send()
        await outcome?.abandon(health: health, records: HealthSyncRecords(unkept: unkept, removals: removals), lost: sut, queue: queue)

        try await queue.enqueue { }
        #expect(sut.entries.isEmpty)
        #expect(sut.savedCount == 0)
        verify(health).save(.value(entry)).called(.once)
    }

    @Test func twoEntriesLostAreBothHeldInOrder() {
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let second = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000), kind: .backPain)
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        let expected = [LostMigraine(entry: first, standing: .notSaved), LostMigraine(entry: second, standing: .notSaved)]

        for entry in [first, second] {
            MigraineLogState.failed(entry)
                .abandon(
                    health: MockHealthService(),
                    records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), lost: sut, queue: queue
                )
        }

        #expect(sut.entries == expected)
    }

    @Test func tryingAgainSavesTheSameEntryAndCopiesItToHealth() async throws {
        let appended = Mutex<[MigraineEntry]>([])
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { entry in DeferredTask { appended.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(entry)
        let expected = LostMigraine(entry: entry, standing: .saved)

        let work = sut.retry(
            entry.id, log: log, health: health,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), queue: queue
        )
        let actual = try await #require(work).value

        let onceSaved = sut.retry(
            entry.id, log: log, health: health,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), queue: queue
        )
        try await queue.enqueue { }
        #expect(onceSaved == nil)
        #expect(actual == expected)
        #expect(sut.entries == [expected])
        #expect(sut.savedCount == 1)
        #expect(appended.withLock { $0 } == [entry])
        verify(health).save(.value(entry)).called(.once)
    }

    @Test func anEntryThatStillCantBeSavedStaysAndCanBeTriedAgain() async throws {
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000))
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(entry)
        sut.insert(other)
        let expected = LostMigraine(entry: entry, standing: .stillNotSaved)
        let expectedEntries = [expected, LostMigraine(entry: other, standing: .notSaved)]

        for _ in 1 ... 2 {
            let work = sut.retry(
                entry.id, log: log, health: MockHealthService(),
                records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), queue: queue
            )
            let actual = try await #require(work).value
            #expect(actual == expected)
        }

        #expect(sut.entries == expectedEntries)
        #expect(sut.savedCount == 0)
        verify(log).append(.value(entry)).called(2)
    }

    @Test func anEntryBeingSavedIsNeitherSavedTwiceNorDismissed() async throws {
        let ended = SingleValueSubject<Void>()
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { _ in
            DeferredTask {
                try await ended.execute()
                throw MigraineLogError.cannotSave
            }.eraseToAnyUnitOfWork()
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(entry)
        let expected = [LostMigraine(entry: entry, standing: .saving)]

        let work = sut.retry(
            entry.id, log: log, health: MockHealthService(),
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), queue: queue
        )
        let second = sut.retry(
            entry.id, log: log, health: MockHealthService(),
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), queue: queue
        )
        sut.dismiss(entry.id)
        let actual = sut.entries
        try ended.send()
        _ = await work?.value

        #expect(second == nil)
        #expect(actual == expected)
        verify(log).append(.any).called(.once)
    }

    // SwiftUI reads the entries on the main actor, and hears of a change on the thread that makes it.
    @Test func aSaveTriedAgainFromAnywhereEndsOnTheMainActor() async throws {
        let release = SingleValueSubject<Void>()
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { _ in DeferredTask { try await release.execute() }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .backPain)
        let changedOnMain = Mutex<[Bool]>([])
        let sut = LostMigraines()
        sut.insert(entry)

        let work = sut.retry(
            entry.id, log: log, health: MockHealthService(),
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), queue: SerialTaskQueue()
        )
        withObservationTracking {
            _ = sut.entries
        } onChange: {
            changedOnMain.withLock { $0.append(Thread.isMainThread) }
        }
        try release.send()
        _ = await work?.value

        let actual = changedOnMain.withLock { $0 }
        #expect(actual == [true])
    }

    @Test func dismissingAnEntryDropsItAlone() {
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let second = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000))
        let sut = LostMigraines()
        sut.insert(first)
        sut.insert(second)
        let expected = [LostMigraine(entry: second, standing: .notSaved)]

        sut.dismiss(first.id)

        #expect(sut.entries == expected)
    }

    @Test func puttingAwayTheSavedLeavesTheLost() async throws {
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let saved = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .backPain)
        let lost = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000))
        let sut = LostMigraines()
        sut.insert(saved)
        sut.insert(lost)
        let expected = [LostMigraine(entry: lost, standing: .notSaved)]
        let work = sut.retry(
            saved.id, log: log, health: MockHealthService(),
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), queue: SerialTaskQueue()
        )
        _ = await work?.value

        sut.putAwaySaved()

        #expect(sut.entries == expected)
    }

    // The record says one thing was done at a time.
    @Test func tryingAnotherAgainPutsAwayTheOneSaved() async throws {
        let ended = SingleValueSubject<Void>()
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .backPain)
        let second = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000), kind: .backPain)
        let log = MockMigraineLogStore()
        given(log).append(.any).willProduce { entry in
            DeferredTask { if entry.id == second.id { try await ended.execute() } }.eraseToAnyUnitOfWork()
        }
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(first)
        sut.insert(second)
        let expected = [LostMigraine(entry: second, standing: .saving)]
        let firstWork = sut.retry(
            first.id, log: log, health: MockHealthService(),
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), queue: queue
        )
        _ = await firstWork?.value

        let work = sut.retry(
            second.id, log: log, health: MockHealthService(),
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), queue: queue
        )
        let actual = sut.entries
        try ended.send()
        _ = await work?.value

        #expect(actual == expected)
    }

    @Test func aViewReadingTheEntriesHearsOfOneLost() {
        let changed = Mutex(false)
        let sut = LostMigraines()

        withObservationTracking {
            _ = sut.entries
        } onChange: {
            changed.withLock { $0 = true }
        }
        sut.insert(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320)))

        #expect(changed.withLock { $0 })
    }
}

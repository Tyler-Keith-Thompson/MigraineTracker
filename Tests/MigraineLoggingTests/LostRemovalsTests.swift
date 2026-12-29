import Afluent
import AfluentTesting
import Clocks
import Foundation
import HealthService
import MigraineLog
import Mockable
import Synchronization
import Testing
@testable import MigraineLogging

// An entry whose removal ends after the screen it was asked for on went away. The removal is held behind a
// subject the test sends, so the screen leaves while it runs, as LostMigrainesTests holds a save.
@Suite(.timeLimit(.minutes(1)))
struct LostRemovalsTests {
    @Test func anUndoThatFailsAfterTheScreenLeftIsLostAndTheMigraineKeptInHealth() async throws {
        let ended = SingleValueSubject<Void>()
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in
            DeferredTask {
                try await ended.execute()
                throw MigraineLogError.cannotSave
            }.eraseToAnyUnitOfWork()
        }
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .headache)
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        records.unkept.insert(entry)
        let queue = SerialTaskQueue()
        let removing = MigraineLogState.removing(entry)
        let sut = LostMigraines()
        let expected = [LostMigraine(entry: entry, change: .removal, standing: .failed)]

        async let outcome = removing.outcome(log: log, health: health, records: records, queue: queue, undoClock: AnyClock(TestClock()))
        _ = removing.leave(health: health, records: records, queue: queue)
        try ended.send()
        await outcome?.abandon(health: health, records: records, lost: sut, queue: queue)

        try await queue.enqueue { }
        #expect(sut.entries == expected)
        #expect(sut.changeCount == 0)
        verify(health).save(.value(entry)).called(.once)
    }

    // What the person believes already, whether the log held the entry or no longer did.
    @Test(arguments: [nil, MigraineLogError.entryNotFound])
    func anUndoThatWorksAfterTheScreenLeftReportsNothing(error: MigraineLogError?) async throws {
        let ended = SingleValueSubject<Void>()
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in
            DeferredTask {
                try await ended.execute()
                if let error { throw error }
            }.eraseToAnyUnitOfWork()
        }
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        records.unkept.insert(entry)
        let queue = SerialTaskQueue()
        let removing = MigraineLogState.removing(entry)
        let sut = LostMigraines()

        async let outcome = removing.outcome(log: log, health: health, records: records, queue: queue, undoClock: AnyClock(TestClock()))
        _ = removing.leave(health: health, records: records, queue: queue)
        try ended.send()
        await outcome?.abandon(health: health, records: records, lost: sut, queue: queue)

        try await queue.enqueue { }
        #expect(sut.entries.isEmpty)
        // Counted, so a screen that read the log before the removal ended reads it again.
        #expect(sut.changeCount == 1)
        verify(health).delete(.value(entry)).called(.once)
    }

    @Test(arguments: [nil, MigraineLogError.entryNotFound])
    func tryingAgainRemovesTheEntryFromTheLogAndFromHealth(error: MigraineLogError?) async throws {
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in DeferredTask { if let error { throw error } }.eraseToAnyUnitOfWork() }
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(entry, change: .removal)
        let expected = LostMigraine(entry: entry, change: .removal, standing: .done)

        let work = sut.retry(LostMigraine.Identifier(of: .removal, to: entry), log: log, health: health, records: records, queue: queue)
        let actual = try await #require(work).value

        let onceRemoved = sut.retry(LostMigraine.Identifier(of: .removal, to: entry), log: log, health: health, records: records, queue: queue)
        try await queue.enqueue { }
        #expect(onceRemoved == nil)
        #expect(actual == expected)
        #expect(sut.entries == [expected])
        #expect(sut.changeCount == 1)
        verify(log)
            .remove(.value(entry)).called(.once)
            .append(.any).called(.never)
        verify(health)
            .delete(.value(entry)).called(.once)
            .save(.any).called(.never)
    }

    @Test func anEntryThatStillCantBeRemovedStaysAndCanBeTriedAgain() async throws {
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(entry, change: .removal)
        let expected = LostMigraine(entry: entry, change: .removal, standing: .failedAgain)

        for _ in 1 ... 2 {
            let work = sut.retry(
                LostMigraine.Identifier(of: .removal, to: entry), log: log, health: MockHealthService(), records: records, queue: queue
            )
            let actual = try await #require(work).value
            #expect(actual == expected)
        }

        #expect(sut.entries == [expected])
        #expect(sut.changeCount == 0)
        verify(log).remove(.value(entry)).called(2)
    }

    @Test func anEntryBeingRemovedIsNeitherRemovedTwiceNorDismissed() async throws {
        let ended = SingleValueSubject<Void>()
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in
            DeferredTask {
                try await ended.execute()
                throw MigraineLogError.cannotSave
            }.eraseToAnyUnitOfWork()
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(entry, change: .removal)
        let expected = [LostMigraine(entry: entry, change: .removal, standing: .tryingAgain)]

        let work = sut.retry(LostMigraine.Identifier(of: .removal, to: entry), log: log, health: MockHealthService(), records: records, queue: queue)
        let second = sut.retry(
            LostMigraine.Identifier(of: .removal, to: entry), log: log, health: MockHealthService(), records: records, queue: queue
        )
        sut.dismiss(LostMigraine.Identifier(of: .removal, to: entry))
        let actual = sut.entries
        try ended.send()
        _ = await work?.value

        #expect(second == nil)
        #expect(actual == expected)
        verify(log).remove(.any).called(.once)
    }

    @Test func aSaveAndARemovalLostTogetherAreEachTriedAgainAsWhatTheyAre() async throws {
        let log = MockMigraineLogStore()
        given(log)
            .append(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
            .remove(.any).willProduce { _ in DeferredTask { throw MigraineLogError.cannotSave }.eraseToAnyUnitOfWork() }
        // Not a headache, so Health takes no part.
        let saved = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .backPain)
        let removed = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000), kind: .backPain)
        let health = MockHealthService()
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        let expectedLost = [
            LostMigraine(entry: saved, change: .save, standing: .failed), LostMigraine(entry: removed, change: .removal, standing: .failed)
        ]
        // The one saved is put away as the other is tried.
        let expected = [LostMigraine(entry: removed, change: .removal, standing: .failedAgain)]

        MigraineLogState.failed(saved).abandon(health: health, records: records, lost: sut, queue: queue)
        MigraineLogState.notRemoved(removed).abandon(health: health, records: records, lost: sut, queue: queue)
        let actualLost = sut.entries
        for entry in [saved, removed] {
            _ = await sut.retry(LostMigraine.Identifier(of: .removal, to: entry), log: log, health: health, records: records, queue: queue)?.value
        }

        #expect(actualLost == expectedLost)
        #expect(sut.entries == expected)
        #expect(sut.changeCount == 1)
        verify(log)
            .append(.value(saved)).called(.once)
            .append(.any).called(.once)
            .remove(.value(removed)).called(.once)
            .remove(.any).called(.once)
    }

    // Lost anew rather than "still" anything: what failed first was its save, which was made since.
    @Test func anEntrySavedFromTheRecordCanBeLostAgainAsItsRemoval() async throws {
        let log = MockMigraineLogStore()
        given(log)
            .append(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
            .remove(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .backPain)
        let health = MockHealthService()
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(entry, change: .save)
        _ = await sut.retry(LostMigraine.Identifier(of: .removal, to: entry), log: log, health: health, records: records, queue: queue)?.value
        let expectedLost = [LostMigraine(entry: entry, change: .removal, standing: .failed)]
        let expected = [LostMigraine(entry: entry, change: .removal, standing: .done)]

        MigraineLogState.notRemoved(entry).abandon(health: health, records: records, lost: sut, queue: queue)
        let actualLost = sut.entries
        _ = await sut.retry(LostMigraine.Identifier(of: .removal, to: entry), log: log, health: health, records: records, queue: queue)?.value

        #expect(actualLost == expectedLost)
        #expect(sut.entries == expected)
        #expect(sut.changeCount == 2)
    }

    // The failure wasn't of a try made from here, which alone "still" speaks of.
    @Test func aRemovalThatFailsElsewhereWhileItIsHeldIsNotATryFromHere() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let sut = LostMigraines()
        sut.insert(entry, change: .removal)
        let expected = [LostMigraine(entry: entry, change: .removal, standing: .failed)]

        sut.insert(entry, change: .removal)

        #expect(sut.entries == expected)
    }

    // The log finds an entry by the hour it started in, and Health's copy goes by its kind.
    @Test func anEntryChangedSinceIsRemovedAsItIsNow() async throws {
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .backPain)
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000), kind: .backPain)
        let changed = entry.replacingStart(with: Date(timeIntervalSince1970: 1_797_336_000))
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let sut = LostMigraines()
        sut.insert(other, change: .save)
        sut.insert(entry, change: .removal)
        let expected = [
            LostMigraine(entry: other, change: .save, standing: .failed), LostMigraine(entry: changed, change: .removal, standing: .failed)
        ]

        sut.made(.start(changed.start), to: entry.id)
        let actual = sut.entries
        _ = await sut.retry(
            LostMigraine.Identifier(of: .removal, to: entry), log: log, health: MockHealthService(), records: records, queue: SerialTaskQueue()
        )?.value

        #expect(actual == expected)
        verify(log)
            .remove(.value(changed)).called(.once)
            .remove(.any).called(.once)
    }

    @Test func aChangeToAnEntryNotHeldAddsNothing() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let sut = LostMigraines()

        sut.made(.start(entry.start), to: entry.id)

        #expect(sut.entries.isEmpty)
    }

    @Test func dismissingARemovalLeavesTheEntryInTheLog() {
        let log = MockMigraineLogStore()
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let sut = LostMigraines()
        sut.insert(entry, change: .removal)

        sut.dismiss(LostMigraine.Identifier(of: .removal, to: entry))

        #expect(sut.entries.isEmpty)
        verify(log).remove(.any).called(.never)
    }
}

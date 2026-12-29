import Afluent
import AfluentTesting
import Foundation
import HealthService
import MigraineLog
import Mockable
import Testing
@testable import MigraineLogging

// An edit whose save ends once no screen shows it, as HistoryView's editors and Home's toggles hand it over.
// See LostMigrainesTests for a save's and LostRemovalsTests for a removal's.
@Suite(.timeLimit(.minutes(1)))
struct LostEditsTests {
    @Test(arguments: [
        EntryEdit.start(Date(timeIntervalSince1970: 1_797_336_000)), .kind(.jointPain(.knees)), .triggers(Triggers([.stress]))
    ])
    func anEditThatFailedUnseenIsHeldWithWhatWasAskedForAndTheEntryAsItWas(edit: EntryEdit) {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let sut = LostMigraines()
        let expected = [LostMigraine(entry: entry, change: .edit(edit), standing: .failed)]

        sut.abandon(edit, to: entry, isMade: false)

        #expect(sut.entries == expected)
        #expect(sut.changeCount == 0)
    }

    @Test func anEditMadeUnseenReportsNothingAndIsCounted() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let sut = LostMigraines()

        sut.abandon(.kind(.backPain), to: entry, isMade: true)

        #expect(sut.entries.isEmpty)
        #expect(sut.changeCount == 1)
    }

    @Test func editsOfDifferentThingsAreEachHeldAndASecondOfTheSameThingTakesTheFirstOnesPlace() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let first = EntryEdit.start(Date(timeIntervalSince1970: 1_797_336_000))
        let second = EntryEdit.start(Date(timeIntervalSince1970: 1_797_340_000))
        let sut = LostMigraines()
        let expected = [
            LostMigraine(entry: entry, change: .edit(second), standing: .failed),
            LostMigraine(entry: entry, change: .edit(.kind(.backPain)), standing: .failed),
            LostMigraine(entry: entry, change: .edit(.triggers(Triggers([.stress]))), standing: .failed),
            LostMigraine(entry: entry, change: .removal, standing: .failed)
        ]

        sut.abandon(first, to: entry, isMade: false)
        sut.abandon(.kind(.backPain), to: entry, isMade: false)
        sut.abandon(.triggers(Triggers([.stress])), to: entry, isMade: false)
        sut.insert(entry, change: .removal)
        sut.abandon(second, to: entry, isMade: false)

        #expect(sut.entries == expected)
        #expect(Set(sut.entries.map(\.id)).count == 4)
    }

    // The log finds an entry by the hour it started in, so what else is held for it follows.
    @Test func tryingAStartAgainMovesTheEntryInTheLogInHealthAndInWhatElseIsHeldForIt() async throws {
        let log = MockMigraineLogStore()
        given(log)
            .updateStart(of: .any, to: .any).willProduce { _, _ in DeferredTask { }.eraseToAnyUnitOfWork() }
            .updateTriggers(of: .any, to: .any).willProduce { _, _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000))
        let start = Date(timeIntervalSince1970: 1_797_336_000)
        let moved = entry.replacingStart(with: start)
        let triggers = Triggers([.stress])
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(other, change: .removal)
        sut.insert(entry, change: .edit(.triggers(triggers)))
        sut.insert(entry, change: .edit(.start(start)))
        let expected = LostMigraine(entry: moved, change: .edit(.start(start)), standing: .done)
        let expectedEntries = [
            LostMigraine(entry: other, change: .removal, standing: .failed),
            LostMigraine(entry: moved, change: .edit(.triggers(triggers)), standing: .failed),
            expected
        ]
        let expectedTriggers = LostMigraine(entry: moved.replacingTriggers(with: triggers), change: .edit(.triggers(triggers)), standing: .done)

        let actual = await sut.retry(
            LostMigraine.Identifier(of: .edit(.start(start)), to: entry), log: log, health: health, records: records, queue: queue
        )?.value
        let actualEntries = sut.entries
        let actualTriggers = await sut.retry(
            LostMigraine.Identifier(of: .edit(.triggers(triggers)), to: entry), log: log, health: health, records: records, queue: queue
        )?.value

        try await queue.enqueue { }
        #expect(actual == expected)
        #expect(actualEntries == expectedEntries)
        #expect(actualTriggers == expectedTriggers)
        #expect(sut.changeCount == 2)
        verify(log)
            .updateStart(of: .value(entry), to: .value(start)).called(.once)
            .updateTriggers(of: .value(moved), to: .value(triggers)).called(.once)
        // Once each, for the start: Health holds no triggers.
        verify(health)
            .delete(.any).called(.once)
            .save(.value(moved)).called(.once)
            .save(.any).called(.once)
    }

    @Test func tryingAKindAgainTakesOutOfHealthWhatIsNoLongerAHeadache() async throws {
        let log = MockMigraineLogStore()
        given(log).updateKind(of: .any, to: .any).willProduce { _, _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let edit = EntryEdit.kind(.jointPain(.knees))
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(entry, change: .edit(edit))
        let expected = LostMigraine(entry: entry.replacingKind(with: .jointPain(.knees)), change: .edit(edit), standing: .done)

        let actual = await sut.retry(
            LostMigraine.Identifier(of: .edit(edit), to: entry), log: log, health: health, records: records, queue: queue
        )?.value

        try await queue.enqueue { }
        #expect(actual == expected)
        verify(log).updateKind(of: .value(entry), to: .value(.jointPain(.knees))).called(.once)
        verify(health)
            .delete(.any).called(.once)
            .save(.any).called(.never)
    }

    // Undo's own end writes it, or Undo takes it back.
    @Test func tryingAStartAgainLeavesHealthsNewCopyToUndoWhileItHoldsTheEntry() async throws {
        let log = MockMigraineLogStore()
        given(log).updateStart(of: .any, to: .any).willProduce { _, _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let edit = EntryEdit.start(Date(timeIntervalSince1970: 1_797_336_000))
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        records.unkept.insert(entry)
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(entry, change: .edit(edit))

        _ = await sut.retry(LostMigraine.Identifier(of: .edit(edit), to: entry), log: log, health: health, records: records, queue: queue)?.value

        try await queue.enqueue { }
        #expect(records.unkept.contains(entry.id))
        verify(health).save(.any).called(.never)
    }

    @Test(arguments: [MigraineLogError.cannotSave, .entryNotFound])
    func anEditThatStillCantBeMadeStaysAndCanBeTriedAgain(error: MigraineLogError) async throws {
        let log = MockMigraineLogStore()
        given(log).updateStart(of: .any, to: .any).willProduce { _, _ in DeferredTask { throw error }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let edit = EntryEdit.start(Date(timeIntervalSince1970: 1_797_336_000))
        let health = MockHealthService()
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(entry, change: .edit(edit))
        let expected = LostMigraine(entry: entry, change: .edit(edit), standing: .failedAgain)

        for _ in 1 ... 2 {
            let work = sut.retry(LostMigraine.Identifier(of: .edit(edit), to: entry), log: log, health: health, records: records, queue: queue)
            let actual = try await #require(work).value
            #expect(actual == expected)
        }

        try await queue.enqueue { }
        #expect(sut.entries == [expected])
        #expect(sut.changeCount == 0)
        #expect(records.removals.identifiers.isEmpty)
        verify(log).updateStart(of: .value(entry), to: .any).called(2)
        verify(health).delete(.any).called(.never)
    }

    // The store throws its own errors alone, but any other must not read as made.
    @Test func anEditStoppedByAnotherErrorIsntMade() async throws {
        let log = MockMigraineLogStore()
        given(log).updateKind(of: .any, to: .any).willProduce { _, _ in DeferredTask { throw CocoaError(.fileWriteUnknown) }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())

        let isMade = await EntryEdit.kind(.backPain).make(
            to: entry, in: log, health: MockHealthService(), records: records, queue: SerialTaskQueue()
        ).value

        #expect(!isMade)
    }

    // Two at once could look for the entry where the other has just moved it from.
    @Test func oneChangeToAnEntryIsTriedAgainAtATimeAndAnotherEntrysMeanwhile() async throws {
        let ended = SingleValueSubject<Void>()
        let log = MockMigraineLogStore()
        given(log)
            .updateStart(of: .any, to: .any).willProduce { _, _ in DeferredTask { try await ended.execute() }.eraseToAnyUnitOfWork() }
            .updateTriggers(of: .any, to: .any).willProduce { _, _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .backPain)
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000), kind: .backPain)
        let start = EntryEdit.start(Date(timeIntervalSince1970: 1_797_336_000))
        let triggers = EntryEdit.triggers(Triggers([.stress]))
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let queue = SerialTaskQueue()
        let sut = LostMigraines()
        sut.insert(entry, change: .edit(start))
        sut.insert(entry, change: .edit(triggers))
        sut.insert(other, change: .edit(triggers))

        let work = sut.retry(
            LostMigraine.Identifier(of: .edit(start), to: entry), log: log, health: MockHealthService(), records: records, queue: queue
        )
        let second = sut.retry(
            LostMigraine.Identifier(of: .edit(triggers), to: entry), log: log, health: MockHealthService(), records: records, queue: queue
        )
        let canTryMeanwhile = sut.entries.map(sut.entries.canTryAgain)
        let elsewhere = sut.retry(
            LostMigraine.Identifier(of: .edit(triggers), to: other), log: log, health: MockHealthService(), records: records, queue: queue
        )
        _ = await elsewhere?.value
        try ended.send()
        _ = await work?.value
        let canTryAfter = sut.entries.map(sut.entries.canTryAgain)

        #expect(second == nil)
        #expect(elsewhere != nil)
        #expect(canTryMeanwhile == [false, false, true])
        // Both made; the triggers can be tried now.
        #expect(canTryAfter == [false, true, false])
    }

    // Trying the older one again would undo the newer.
    @Test func anEditMadeOnAScreenDropsAnEarlierFailureOfTheSameThingAloneAndTheRestFollowIt() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000))
        let older = EntryEdit.start(Date(timeIntervalSince1970: 1_797_336_000))
        let newer = Date(timeIntervalSince1970: 1_797_330_000)
        let sut = LostMigraines()
        sut.insert(entry, change: .edit(older))
        sut.insert(entry, change: .edit(.kind(.backPain)))
        sut.insert(other, change: .edit(older))
        let expected = [
            LostMigraine(entry: entry.replacingStart(with: newer), change: .edit(.kind(.backPain)), standing: .failed),
            LostMigraine(entry: other, change: .edit(older), standing: .failed)
        ]

        sut.made(.start(newer), to: entry.id)

        #expect(sut.entries == expected)
        #expect(sut.changeCount == 0)
    }

    @Test func anEntryRemovedFromTheRecordTakesItsLostEditsWithIt() async throws {
        let log = MockMigraineLogStore()
        given(log).remove(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .backPain)
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000), kind: .backPain)
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let sut = LostMigraines()
        sut.insert(entry, change: .edit(.kind(.headache)))
        sut.insert(entry, change: .removal)
        sut.insert(other, change: .edit(.kind(.headache)))
        let expected = [
            LostMigraine(entry: entry, change: .removal, standing: .done),
            LostMigraine(entry: other, change: .edit(.kind(.headache)), standing: .failed)
        ]

        _ = await sut.retry(
            LostMigraine.Identifier(of: .removal, to: entry), log: log, health: MockHealthService(), records: records, queue: SerialTaskQueue()
        )?.value

        #expect(sut.entries == expected)
        #expect(sut.changeCount == 1)
    }

    @Test func anEntryRemovedOnAScreenLeavesNothingHeldForIt() {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000))
        let sut = LostMigraines()
        sut.insert(entry, change: .removal)
        sut.insert(entry, change: .edit(.kind(.headache)))
        sut.insert(other, change: .removal)
        let expected = [LostMigraine(entry: other, change: .removal, standing: .failed)]

        sut.removed(entry)

        #expect(sut.entries == expected)
    }

    // Nothing is left to say of a change to an entry that is gone.
    @Test func anEditTriedAgainWhoseEntryIsRemovedMeanwhileEndsInNothing() async throws {
        let ended = SingleValueSubject<Void>()
        let log = MockMigraineLogStore()
        given(log).updateTriggers(of: .any, to: .any).willProduce { _, _ in
            DeferredTask {
                try await ended.execute()
                throw MigraineLogError.entryNotFound
            }.eraseToAnyUnitOfWork()
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let edit = EntryEdit.triggers(Triggers([.stress]))
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let sut = LostMigraines()
        sut.insert(entry, change: .edit(edit))

        let work = sut.retry(
            LostMigraine.Identifier(of: .edit(edit), to: entry), log: log, health: MockHealthService(), records: records, queue: SerialTaskQueue()
        )
        sut.removed(entry)
        try ended.send()
        let actual = try await #require(work).value

        #expect(actual == nil)
        #expect(sut.entries.isEmpty)
    }
}

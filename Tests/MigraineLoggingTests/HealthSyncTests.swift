import Afluent
import AfluentTesting
import Foundation
import HealthService
import MigraineLog
import Mockable
import Synchronization
import Testing
@testable import MigraineLogging

// Each write is a job on the queue that nothing waits for, so the test waits on what the job does:
// a mocked Health write that opens a gate, or, for a job that must write nothing, a later job on the
// same queue, which runs only once it has finished. The log is a mock that hands back what the test
// gives it, the wall clock one at a fixed time.
@Suite(.timeLimit(.minutes(1)))
struct HealthSyncTests {
    @Test func aKeptMigraineIsSavedWithoutAskingOnceThePersonHasBeenAsked() async throws {
        let saved = SingleValueSubject<MigraineEntry>()
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { try? saved.send(entry) }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)
        let queue = SerialTaskQueue()
        let expected = entry

        HealthSync.keep(
            entry, migraineLog: MockMigraineLogStore(), health: health,
            records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = try await saved.execute()
        #expect(actual == expected)
        verify(health).requestAuthorization().called(.never)
    }

    // The person is asked the first time, and every migraine the log holds then goes, earliest first,
    // the kept one among them.
    @Test func theFirstKeptMigraineAsksAndThenSavesEveryMigraineInTheLog() async throws {
        let earlier = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [earlier, entry] }.eraseToAnyUnitOfWork() }
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let record = UnkeptMigraines()
        record.insert(entry)
        let queue = SerialTaskQueue()
        let expected = [earlier, entry]

        HealthSync.keep(
            entry, migraineLog: log, health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = saves.withLock { $0 }
        #expect(actual == expected)
        verify(health).requestAuthorization().called(.once)
    }

    // Asking can wait behind a slow write while another screen logs a migraine; the save after the
    // answer leaves out the ones still not kept when the log is read.
    @Test func theFirstKeptMigraineLeavesOutTheMigrainesNotKeptOnAnyScreen() async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let elsewhere = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_500))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [entry, elsewhere] }.eraseToAnyUnitOfWork() }
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let record = UnkeptMigraines()
        record.insert(entry)
        record.insert(elsewhere)
        let queue = SerialTaskQueue()
        let expected = [entry]

        HealthSync.keep(
            entry, migraineLog: log, health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = saves.withLock { $0 }
        #expect(actual == expected)
    }

    @Test func keepingAMigraineTakesItOutOfTheRecordOfThoseNotKept() async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_500))
        let record = UnkeptMigraines()
        record.insert(entry)
        record.insert(other)
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let queue = SerialTaskQueue()

        HealthSync.keep(
            entry, migraineLog: MockMigraineLogStore(), health: health,
            records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        #expect(!record.contains(entry.id))
        #expect(record.contains(other.id))
    }

    @Test func savingAMigraineAnotherTookThePlaceOfTakesItOutOfTheRecordOfThoseNotKept() async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_500))
        let record = UnkeptMigraines()
        record.insert(entry)
        record.insert(other)
        let health = MockHealthService()
        given(health).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
        let queue = SerialTaskQueue()

        HealthSync.save(entry, to: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue)

        try await queue.enqueue { }
        #expect(!record.contains(entry.id))
        #expect(record.contains(other.id))
    }

    @Test func aMigraineKeptByAnotherTakingItsPlaceIsSavedOnceThePersonHasBeenAsked() async throws {
        let saved = SingleValueSubject<MigraineEntry>()
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { try? saved.send(entry) }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)
        let queue = SerialTaskQueue()
        let expected = entry

        HealthSync.save(entry, to: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue)

        try await queue.enqueue { }
        let actual = try await saved.execute()
        #expect(actual == expected)
    }

    @Test func aMigraineKeptByAnotherTakingItsPlaceNeverAsks() async throws {
        let health = MockHealthService()
        given(health).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
        let queue = SerialTaskQueue()
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)

        HealthSync.save(entry, to: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue)

        try await queue.enqueue { }
        verify(health)
            .requestAuthorization().called(.never)
            .save(.any).called(.never)
    }

    // Kept by a later migraine and by the screen going away before either job runs: the first job
    // takes it out of the record and writes it, and the second finds it gone.
    @Test func aMigraineHandedOverTwiceIsSavedOnce() async throws {
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let record = UnkeptMigraines()
        record.insert(entry)
        let queue = SerialTaskQueue()

        HealthSync.save(entry, to: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue)
        HealthSync.save(entry, to: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue)
        HealthSync.keep(
            entry, migraineLog: MockMigraineLogStore(), health: health,
            records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        verify(health).save(.any).called(.once)
        #expect(!record.contains(entry.id))
    }

    // Deleted or undone before the job ran: the removal took it out of the record, and its removal
    // from Health is queued behind this job.
    @Test func aSaveOfAMigraineTheRecordNoLongerHoldsWritesNothing() async throws {
        let health = MockHealthService()
        given(health).needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let queue = SerialTaskQueue()

        HealthSync.save(entry, to: health, records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue)

        try await queue.enqueue { }
        verify(health)
            .needsAuthorization().called(.never)
            .save(.any).called(.never)
    }

    @Test func keepingAMigraineTheRecordNoLongerHoldsNeitherAsksNorWrites() async throws {
        let health = MockHealthService()
        given(health).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let queue = SerialTaskQueue()

        HealthSync.keep(
            entry, migraineLog: MockMigraineLogStore(), health: health,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        verify(health)
            .needsAuthorization().called(.never)
            .requestAuthorization().called(.never)
            .save(.any).called(.never)
    }

    // A catch-up that runs before a kept migraine's own job leaves it to that job.
    @Test func aCatchUpBeforeAKeptMigrainesSaveRunsLeavesItToThatSave() async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [entry] }.eraseToAnyUnitOfWork() }
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_380))
        let record = UnkeptMigraines()
        record.insert(entry)
        let queue = SerialTaskQueue()

        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )
        HealthSync.save(entry, to: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue)

        try await queue.enqueue { }
        verify(health).save(.any).called(.once)
    }

    @Test func aRemovedMigraineIsDeletedFromHealth() async throws {
        let deleted = SingleValueSubject<MigraineEntry>()
        let health = MockHealthService()
        given(health).delete(.any).willProduce { entry in DeferredTask { try? deleted.send(entry) }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let queue = SerialTaskQueue()
        let expected = entry

        HealthSync.delete(entry, from: health, removals: _PendingHealthRemovals(), on: queue)

        try await queue.enqueue { }
        let actual = try await deleted.execute()
        #expect(actual == expected)
    }

    // Before the clock's time and other than the one Undo can still take back.
    @Test func catchingUpSavesTheMigrainesLoggedBeforeNowButTheOneNotKept() async throws {
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
        let unkept = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_000))
        let later = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_500))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [first, unkept, later] }.eraseToAnyUnitOfWork() }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let record = UnkeptMigraines()
        record.insert(unkept)
        let queue = SerialTaskQueue()
        let expected = [first]

        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = saves.withLock { $0 }
        #expect(actual == expected)
    }

    // The job waits behind a write that holds the queue while a screen adds a migraine; the ones
    // left out are those the record holds when the job runs, not when it was queued.
    @Test func catchingUpLeavesOutTheMigraineNotKeptWhenTheJobRunsRatherThanWhenItIsQueued() async throws {
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
        let added = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_300_000))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [first, added] }.eraseToAnyUnitOfWork() }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let record = UnkeptMigraines()
        let release = SingleValueSubject<Void>()
        let queue = SerialTaskQueue()
        queue.enqueueWithoutWaiting { try? await release.execute() }
        let expected = [first]

        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )
        record.insert(added)
        try release.send()

        try await queue.enqueue { }
        let actual = saves.withLock { $0 }
        #expect(actual == expected)
    }

    // A migraine a screen adds while the job reads the log may be in what it reads, so the record is
    // read once the read is done.
    @Test func catchingUpAsksForTheMigraineNotKeptOnceTheLogIsRead() async throws {
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
        let added = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_300_000))
        let reading = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in
            DeferredTask {
                try? reading.send()
                try await release.execute()
                return [first, added]
            }.eraseToAnyUnitOfWork()
        }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let record = UnkeptMigraines()
        let queue = SerialTaskQueue()
        let expected = [first]

        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )
        try await reading.execute()
        record.insert(added)
        try release.send()

        try await queue.enqueue { }
        let actual = saves.withLock { $0 }
        #expect(actual == expected)
    }

    @Test func catchingUpBeforeThePersonHasBeenAskedSavesNothing() async throws {
        let log = MockMigraineLogStore()
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
        let health = MockHealthService()
        given(health).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
        let queue = SerialTaskQueue()

        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        verify(log).entries(in: .any).called(.never)
        verify(health)
            .requestAuthorization().called(.never)
            .save(.any).called(.never)
    }

    // One refused save leaves the rest to be tried.
    @Test func aSaveHealthCantMakeLeavesTheRestToBeSaved() async throws {
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
        let second = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_300_000))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [first, second] }.eraseToAnyUnitOfWork() }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.value(first)).willProduce { _ in DeferredTask { throw HealthServiceError.cannotSave }.eraseToAnyUnitOfWork() }
            .save(.value(second)).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let queue = SerialTaskQueue()
        let expected = [second]

        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = saves.withLock { $0 }
        #expect(actual == expected)
    }

    // Access off ends it, since every later save would fail the same way.
    @Test func healthWithAccessOffEndsTheCatchUp() async throws {
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920))
        let second = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_300_000))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [first, second] }.eraseToAnyUnitOfWork() }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { throw HealthServiceError.notAuthorized }.eraseToAnyUnitOfWork() }
        let queue = SerialTaskQueue()

        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        verify(health).save(.any).called(.once)
    }
}

import Afluent
import AfluentTesting
import Foundation
import HealthService
import MigraineLog
import Mockable
import Synchronization
import Testing
@testable import MigraineLogging

// Migraines and headaches go to Health; joint pain, back pain and a kind the person named never do,
// and keeping one never asks for access. Each write is a job on the queue that nothing waits for, so
// the test waits on a later job on the same queue, which runs only once the earlier ones have
// finished.
@Suite(.timeLimit(.minutes(1)))
struct HealthSyncKindTests {
    @Test func aKeptHeadacheIsSavedLikeAMigraine() async throws {
        let saved = SingleValueSubject<MigraineEntry>()
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { try? saved.send(entry) }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .headache)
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
    }

    // The person hasn't been asked, so keeping a migraine would show HealthKit's sheet; keeping joint
    // pain shows nothing.
    @Test(arguments: [PainKind.jointPain(nil), .backPain, .other(name: try PainName("Sinus pain"))] as [PainKind])
    func keepingAnotherKindNeitherAsksNorWritesAndTakesItOutOfTheRecord(kind: PainKind) async throws {
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: kind)
        let record = UnkeptMigraines()
        record.insert(entry)
        let queue = SerialTaskQueue()

        HealthSync.keep(
            entry, migraineLog: log, health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = record.contains(entry.id)
        #expect(!actual)
        verify(health)
            .needsAuthorization().called(.never)
            .requestAuthorization().called(.never)
            .save(.any).called(.never)
        verify(log).entries(in: .any).called(.never)
    }

    @Test func savingAnotherKindNeitherAsksNorWritesAndTakesItOutOfTheRecord() async throws {
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .jointPain(.knees))
        let record = UnkeptMigraines()
        record.insert(entry)
        let queue = SerialTaskQueue()

        HealthSync.save(entry, to: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue)

        try await queue.enqueue { }
        let actual = record.contains(entry.id)
        #expect(!actual)
        verify(health)
            .needsAuthorization().called(.never)
            .save(.any).called(.never)
    }

    @Test func deletingAnotherKindNeverReachesHealth() async throws {
        let health = MockHealthService()
        given(health).delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .backPain)
        let queue = SerialTaskQueue()

        HealthSync.delete(entry, from: health, removals: _PendingHealthRemovals(), on: queue)

        try await queue.enqueue { }
        verify(health).delete(.any).called(.never)
    }

    @Test func deletingAHeadacheRemovesItFromHealth() async throws {
        let deleted = SingleValueSubject<MigraineEntry>()
        let health = MockHealthService()
        given(health).delete(.any).willProduce { entry in DeferredTask { try? deleted.send(entry) }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .headache)
        let queue = SerialTaskQueue()
        let expected = entry

        HealthSync.delete(entry, from: health, removals: _PendingHealthRemovals(), on: queue)

        try await queue.enqueue { }
        let actual = try await deleted.execute()
        #expect(actual == expected)
    }

    // The log holds one of each kind, all kept and before now; only the migraine and the headache go.
    @Test func catchingUpSavesTheMigrainesAndHeadachesAndSkipsEveryOtherKind() async throws {
        let migraine = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920), kind: .migraine)
        let joints = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_270_000), kind: .jointPain(.hips))
        let headache = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_280_000), kind: .headache)
        let back = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_290_000), kind: .backPain)
        let named = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_300_000), kind: .other(name: try PainName("Jaw")))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [migraine, joints, headache, back, named] }.eraseToAnyUnitOfWork() }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_320))
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let queue = SerialTaskQueue()
        let expected = [migraine, headache]

        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = saves.withLock { $0 }
        #expect(actual == expected)
    }

    // The first migraine kept asks, then writes the log's migraines and headaches and nothing else.
    @Test func theFirstKeptMigraineSavesTheLogsMigrainesAndHeadachesAlone() async throws {
        let joints = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_262_920), kind: .jointPain(nil))
        let headache = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_270_000), kind: .headache)
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [joints, headache, entry] }.eraseToAnyUnitOfWork() }
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let record = UnkeptMigraines()
        record.insert(entry)
        let queue = SerialTaskQueue()
        let expected = [headache, entry]

        HealthSync.keep(
            entry, migraineLog: log, health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = saves.withLock { $0 }
        #expect(actual == expected)
    }
}

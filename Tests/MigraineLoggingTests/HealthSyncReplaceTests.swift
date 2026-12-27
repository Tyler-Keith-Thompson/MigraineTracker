import Afluent
import AfluentTesting
import Foundation
import HealthService
import MigraineLog
import Mockable
import Synchronization
import Testing
@testable import MigraineLogging

// An entry whose start or kind changed: Health's copy is removed and written again at the change,
// removed when it is no longer a migraine or a headache, and written when it becomes one. Each write
// is a job on the queue that nothing waits for, so the test waits on a later job on the same queue,
// which runs only once the earlier ones have finished. The calls Health takes are recorded in order.
@Suite(.timeLimit(.minutes(1)))
struct HealthSyncReplaceTests {
    /// A call Health took.
    enum Call: Equatable {
        case delete(MigraineEntry)
        case save(MigraineEntry)
    }

    @Test func aMigraineWhoseStartMovedIsRemovedThenWrittenAtTheNewStart() async throws {
        let calls = Mutex<[Call]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.delete(entry)) } }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.save(entry)) } }.eraseToAnyUnitOfWork() }
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let changed = original.replacingStart(with: Date(timeIntervalSince1970: 1_797_340_000))
        let queue = SerialTaskQueue()
        let expected = [Call.delete(original), .save(changed)]

        HealthSync.replace(
            original, with: changed, health: health,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = calls.withLock { $0 }
        #expect(actual == expected)
    }

    @Test func aMigraineThatBecomesAHeadacheIsWrittenAsTheHeadache() async throws {
        let calls = Mutex<[Call]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.delete(entry)) } }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.save(entry)) } }.eraseToAnyUnitOfWork() }
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let changed = original.replacingKind(with: .headache)
        let queue = SerialTaskQueue()
        let expected = [Call.delete(original), .save(changed)]

        HealthSync.replace(
            original, with: changed, health: health,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = calls.withLock { $0 }
        #expect(actual == expected)
    }

    @Test(arguments: [PainKind.jointPain(.knees), .backPain, .other(name: try PainName("Sinus pain"))] as [PainKind])
    func aMigraineThatBecomesAnotherKindIsRemovedAndNotWritten(kind: PainKind) async throws {
        let calls = Mutex<[Call]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.delete(entry)) } }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.save(entry)) } }.eraseToAnyUnitOfWork() }
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let changed = original.replacingKind(with: kind)
        let queue = SerialTaskQueue()
        let expected = [Call.delete(original)]

        HealthSync.replace(
            original, with: changed, health: health,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = calls.withLock { $0 }
        #expect(actual == expected)
        verify(health).needsAuthorization().called(.never)
    }

    @Test func anotherKindThatBecomesAMigraineIsWrittenWithNothingRemoved() async throws {
        let calls = Mutex<[Call]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.delete(entry)) } }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.save(entry)) } }.eraseToAnyUnitOfWork() }
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .jointPain(nil))
        let changed = original.replacingKind(with: .migraine)
        let queue = SerialTaskQueue()
        let expected = [Call.save(changed)]

        HealthSync.replace(
            original, with: changed, health: health,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actual = calls.withLock { $0 }
        #expect(actual == expected)
    }

    @Test func aChangeBetweenTwoOtherKindsAsksHealthNothing() async throws {
        let health = MockHealthService()
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .backPain)
        let changed = original.replacingKind(with: .jointPain(.hips))
        let queue = SerialTaskQueue()

        HealthSync.replace(
            original, with: changed, health: health,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        verify(health)
            .needsAuthorization().called(.never)
            .delete(.any).called(.never)
            .save(.any).called(.never)
    }

    // Undo still shows for it, or its kept write hasn't run: that holder writes it, and the record
    // keeps it.
    @Test func aChangedMigraineTheRecordHoldsIsRemovedAndLeftToItsHolder() async throws {
        let calls = Mutex<[Call]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.delete(entry)) } }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.save(entry)) } }.eraseToAnyUnitOfWork() }
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let changed = original.replacingStart(with: Date(timeIntervalSince1970: 1_797_340_000))
        let record = UnkeptMigraines()
        record.insert(original)
        let queue = SerialTaskQueue()
        let expectedCalls = [Call.delete(original)]
        let expectedHeld = true

        HealthSync.replace(
            original, with: changed, health: health, records: HealthSyncRecords(unkept: record, removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        let actualCalls = calls.withLock { $0 }
        let actualHeld = record.contains(original.id)
        #expect(actualCalls == expectedCalls)
        #expect(actualHeld == expectedHeld)
    }

    // The person hasn't been asked: the sheet would cover the screen they changed it on, so the next
    // catch-up writes it once they say yes.
    @Test func aChangeBeforeThePersonWasAskedWritesNothingAndNeverAsks() async throws {
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let changed = original.replacingKind(with: .headache)
        let queue = SerialTaskQueue()

        HealthSync.replace(
            original, with: changed, health: health,
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals()), on: queue
        )

        try await queue.enqueue { }
        verify(health)
            .requestAuthorization().called(.never)
            .save(.any).called(.never)
    }

    // HealthKit drops a save of a sync identifier it holds at the same version, so a save over the old
    // copy would leave the old start in Health and look done.
    @Test func aRemovalThatFailsHoldsTheChangeBackForACatchUp() async throws {
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { throw HealthServiceError.cannotDelete }.eraseToAnyUnitOfWork() }
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let changed = original.replacingStart(with: Date(timeIntervalSince1970: 1_797_340_000))
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()
        let expected: Set = [original.id]

        HealthSync.replace(
            original, with: changed, health: health, records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )

        try await queue.enqueue { }
        #expect(removals.identifiers == expected)
        verify(health).save(.any).called(.never)
    }
}

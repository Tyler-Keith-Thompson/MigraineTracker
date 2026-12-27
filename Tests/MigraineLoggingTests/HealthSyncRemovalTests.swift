import Afluent
import Foundation
import HealthService
import MigraineLog
import Mockable
import Synchronization
import Testing
@testable import MigraineLogging

// A removal, remembered from when it is asked for until it is made, and tried again. Health here is a mock that records the
// calls it takes in order and fails the removals the test says. As in HealthSyncReplaceTests.swift,
// each test waits on a later job on the same queue.
@Suite(.timeLimit(.minutes(1)))
struct HealthSyncRemovalTests {
    /// A call Health took.
    enum Call: Equatable {
        case delete(MigraineEntry.ID)
        case save(MigraineEntry)
    }

    @Test func aRemovalThatFailsIsRemembered() async throws {
        let health = MockHealthService()
        given(health).delete(.any).willProduce { _ in DeferredTask { throw HealthServiceError.cannotDelete }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()
        let expected: Set = [entry.id]

        HealthSync.delete(entry, from: health, removals: removals, on: queue)

        try await queue.enqueue { }
        #expect(removals.identifiers == expected)
    }

    // The person can turn access on again, with the copy still there.
    @Test func aRemovalRefusedForWantOfAccessIsRemembered() async throws {
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { throw HealthServiceError.notAuthorized }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()
        let expected: Set = [entry.id]

        HealthSync.delete(entry, from: health, removals: removals, on: queue)

        try await queue.enqueue { }
        #expect(removals.identifiers == expected)
    }

    @Test func aRemovalOnADeviceWithNoHealthDataIsNotRemembered() async throws {
        let health = MockHealthService()
        given(health).delete(.any).willProduce { _ in DeferredTask { throw HealthServiceError.unavailable }.eraseToAnyUnitOfWork() }
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()

        HealthSync.delete(MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320)), from: health, removals: removals, on: queue)

        try await queue.enqueue { }
        #expect(removals.identifiers.isEmpty)
    }

    @Test func aRemovalThatWorksIsNotRemembered() async throws {
        let health = MockHealthService()
        given(health).delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let removals = _PendingHealthRemovals()
        removals.insert(entry.id)
        let queue = SerialTaskQueue()

        HealthSync.delete(entry, from: health, removals: removals, on: queue)

        try await queue.enqueue { }
        #expect(removals.identifiers.isEmpty)
    }

    @Test func aCatchUpMakesARemovalThatFailedAndForgetsIt() async throws {
        let deletions = Mutex<[MigraineEntry.ID]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in DeferredTask { deletions.withLock { $0.append(entry.id) } }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
        let removed = UUID()
        let removals = _PendingHealthRemovals()
        removals.insert(removed)
        let queue = SerialTaskQueue()
        let expected = [removed]

        // The second finds nothing left to remove.
        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock, records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )
        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock, records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )

        try await queue.enqueue { }
        let actual = deletions.withLock { $0 }
        #expect(actual == expected)
        #expect(removals.identifiers.isEmpty)
    }

    // One that keeps failing leaves the others to be tried and the log to be copied.
    @Test func aRemovalThatFailsAgainStaysRememberedAndHoldsNothingElseBack() async throws {
        let failing = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000))
        let removed = UUID()
        let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let saves = Mutex<[MigraineEntry]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in
                DeferredTask { if entry.id == failing.id { throw HealthServiceError.cannotDelete } }.eraseToAnyUnitOfWork()
            }
            .save(.any).willProduce { entry in DeferredTask { saves.withLock { $0.append(entry) } }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        // The log still holds the one whose removal fails, as after a change of its start.
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [failing, kept] }.eraseToAnyUnitOfWork() }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
        let removals = _PendingHealthRemovals()
        removals.insert(failing.id)
        removals.insert(removed)
        let queue = SerialTaskQueue()
        let expectedWaiting: Set = [failing.id]
        let expectedSaves = [kept]

        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock, records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )

        try await queue.enqueue { }
        let actualSaves = saves.withLock { $0 }
        #expect(removals.identifiers == expectedWaiting)
        #expect(actualSaves == expectedSaves)
    }

    // The race a retry could lose: the start changed, the old copy's removal failed, and by the time
    // it is tried again Health could hold the new one.
    @Test func aChangeWhoseRemovalFailedIsWrittenOnceByTheCatchUpAndNeverRemovedAfter() async throws {
        let calls = Mutex<[Call]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in
                DeferredTask {
                    let isFirst = calls.withLock { calls in
                        calls.append(.delete(entry.id))
                        return calls.count == 1
                    }
                    if isFirst { throw HealthServiceError.cannotDelete }
                }.eraseToAnyUnitOfWork()
            }
            .save(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.save(entry)) } }.eraseToAnyUnitOfWork() }
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let changed = original.replacingStart(with: Date(timeIntervalSince1970: 1_797_340_000))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [changed] }.eraseToAnyUnitOfWork() }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()
        // The change's removal, then the catch-up's removal and write; the second catch-up's write is
        // the usual one, which HealthKit drops as it holds it.
        let expected = [Call.delete(original.id), .delete(original.id), .save(changed), .save(changed)]

        HealthSync.replace(
            original, with: changed, health: health, records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )
        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock, records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )
        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock, records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )

        try await queue.enqueue { }
        let actual = calls.withLock { $0 }
        #expect(actual == expected)
        #expect(removals.identifiers.isEmpty)
    }

    // A migraine added in History, kept, then moved: its old copy's removal fails, then its new copy
    // is saved by a job of its own.
    @Test func aSaveOfAMigraineWaitingForItsRemovalRemovesTheOldCopyFirst() async throws {
        let calls = Mutex<[Call]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.delete(entry.id)) } }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.save(entry)) } }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let unkept = UnkeptMigraines()
        unkept.insert(entry)
        let removals = _PendingHealthRemovals()
        removals.insert(entry.id)
        let queue = SerialTaskQueue()
        let expected = [Call.delete(entry.id), .save(entry)]

        HealthSync.save(entry, to: health, records: HealthSyncRecords(unkept: unkept, removals: removals), on: queue)

        try await queue.enqueue { }
        let actual = calls.withLock { $0 }
        #expect(actual == expected)
        #expect(removals.identifiers.isEmpty)
    }

    @Test func aKeptMigraineWhoseOldCopyCantBeRemovedIsNotWrittenYet() async throws {
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { throw HealthServiceError.cannotDelete }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let unkept = UnkeptMigraines()
        unkept.insert(entry)
        let removals = _PendingHealthRemovals()
        removals.insert(entry.id)
        let queue = SerialTaskQueue()
        let expected: Set = [entry.id]

        HealthSync.keep(
            entry, migraineLog: MockMigraineLogStore(), health: health, records: HealthSyncRecords(unkept: unkept, removals: removals), on: queue
        )

        try await queue.enqueue { }
        #expect(removals.identifiers == expected)
        verify(health).save(.any).called(.never)
    }

    @Test func aCatchUpBeforeThePersonHasBeenAskedRemovesNothing() async throws {
        let health = MockHealthService()
        given(health).needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
        let removals = _PendingHealthRemovals()
        removals.insert(UUID())
        let queue = SerialTaskQueue()

        HealthSync.catchUp(
            migraineLog: MockMigraineLogStore(), health: health, clock: MockWallClock(),
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )

        try await queue.enqueue { }
        verify(health).delete(.any).called(.never)
        #expect(!removals.identifiers.isEmpty)
    }

    // The app can end while the job waits its turn, so the record can't wait for it.
    @Test func aRemovalIsRememberedAsItIsAskedForBeforeItsJobRuns() async throws {
        let health = MockHealthService()
        given(health).delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()
        let release = SingleValueSubject<Void>()
        queue.enqueueWithoutWaiting { try await release.execute() }
        let expectedWhileWaiting: Set = [entry.id]

        HealthSync.delete(entry, from: health, removals: removals, on: queue)

        let actualWhileWaiting = removals.identifiers
        try release.send()
        try await queue.enqueue { }
        #expect(actualWhileWaiting == expectedWhileWaiting)
        #expect(removals.identifiers.isEmpty)
    }

    @Test func aChangesRemovalIsRememberedAsItIsAskedForBeforeItsJobRuns() async throws {
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { _ in DeferredTask { }.eraseToAnyUnitOfWork() }
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let changed = original.replacingStart(with: Date(timeIntervalSince1970: 1_797_340_000))
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()
        let release = SingleValueSubject<Void>()
        queue.enqueueWithoutWaiting { try await release.execute() }
        let expectedWhileWaiting: Set = [original.id]

        HealthSync.replace(
            original, with: changed, health: health, records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )

        let actualWhileWaiting = removals.identifiers
        try release.send()
        try await queue.enqueue { }
        #expect(actualWhileWaiting == expectedWhileWaiting)
        #expect(removals.identifiers.isEmpty)
    }

    @Test func aKindHealthNeverHoldsIsNotRemembered() async throws {
        let health = MockHealthService()
        let knees = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320), kind: .jointPain(.knees))
        let moved = knees.replacingStart(with: Date(timeIntervalSince1970: 1_797_340_000))
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()

        HealthSync.delete(knees, from: health, removals: removals, on: queue)
        HealthSync.replace(
            knees, with: moved, health: health, records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )

        try await queue.enqueue { }
        #expect(removals.identifiers.isEmpty)
        verify(health).delete(.any).called(.never)
    }

    // The first save finds the removal recorded, makes it and forgets it, then writes the old copy: the
    // change's own job has it to remove again, and the app can end during that too.
    @Test func aRemovalAnEarlierWriteForgotIsRememberedAgainWhileHealthMakesIt() async throws {
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let changed = original.replacingStart(with: Date(timeIntervalSince1970: 1_797_340_000))
        let removals = _PendingHealthRemovals()
        let calls = Mutex<[Call]>([])
        let remembered = Mutex<[Bool]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in
                DeferredTask {
                    calls.withLock { $0.append(.delete(entry.id)) }
                    remembered.withLock { $0.append(removals.identifiers.contains(entry.id)) }
                }.eraseToAnyUnitOfWork()
            }
            .save(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.save(entry)) } }.eraseToAnyUnitOfWork() }
        let unkept = UnkeptMigraines()
        unkept.insert(original)
        let records = HealthSyncRecords(unkept: unkept, removals: removals)
        let queue = SerialTaskQueue()
        let release = SingleValueSubject<Void>()
        queue.enqueueWithoutWaiting { try await release.execute() }
        let expectedCalls = [Call.delete(original.id), .save(original), .delete(original.id), .save(changed)]
        let expectedRemembered = [true, true]

        HealthSync.save(original, to: health, records: records, on: queue)
        HealthSync.replace(original, with: changed, health: health, records: records, on: queue)

        try release.send()
        try await queue.enqueue { }
        let actualCalls = calls.withLock { $0 }
        let actualRemembered = remembered.withLock { $0 }
        #expect(actualCalls == expectedCalls)
        #expect(actualRemembered == expectedRemembered)
        #expect(removals.identifiers.isEmpty)
    }

    // The catch-up makes the removal early; the deletion's own job then finds nothing to remove.
    @Test func aCatchUpQueuedAheadOfADeletionMakesItEarlyAndWritesNothingBack() async throws {
        let calls = Mutex<[Call]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.delete(entry.id)) } }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.save(entry)) } }.eraseToAnyUnitOfWork() }
        let deleted = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        // The deletion is asked for once the entry has left the log.
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [] }.eraseToAnyUnitOfWork() }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()
        let release = SingleValueSubject<Void>()
        queue.enqueueWithoutWaiting { try await release.execute() }
        let expected = [Call.delete(deleted.id), .delete(deleted.id)]

        HealthSync.catchUp(
            migraineLog: log, health: health, clock: clock, records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )
        HealthSync.delete(deleted, from: health, removals: removals, on: queue)

        try release.send()
        try await queue.enqueue { }
        let actual = calls.withLock { $0 }
        #expect(actual == expected)
        #expect(removals.identifiers.isEmpty)
    }

    @Test func aCatchUpQueuedAheadOfAChangeLeavesHealthTheChangedMigraineAlone() async throws {
        let calls = Mutex<[Call]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.delete(entry.id)) } }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.save(entry)) } }.eraseToAnyUnitOfWork() }
        let original = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let changed = original.replacingStart(with: Date(timeIntervalSince1970: 1_797_340_000))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [changed] }.eraseToAnyUnitOfWork() }
        let clock = MockWallClock()
        given(clock).now.willReturn(Date(timeIntervalSince1970: 1_797_349_920))
        let records = HealthSyncRecords(unkept: UnkeptMigraines(), removals: _PendingHealthRemovals())
        let queue = SerialTaskQueue()
        let release = SingleValueSubject<Void>()
        queue.enqueueWithoutWaiting { try await release.execute() }
        let expected = [Call.delete(original.id), .save(changed), .delete(original.id), .save(changed)]

        HealthSync.catchUp(migraineLog: log, health: health, clock: clock, records: records, on: queue)
        HealthSync.replace(original, with: changed, health: health, records: records, on: queue)

        try release.send()
        try await queue.enqueue { }
        let actual = calls.withLock { $0 }
        #expect(actual == expected)
        #expect(records.removals.identifiers.isEmpty)
    }

    // Health refuses a removal before the person was first asked as it does once they said no.
    @Test func aRemovalBeforeThePersonHasBeenAskedIsNotRemembered() async throws {
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { throw HealthServiceError.notAuthorized }.eraseToAnyUnitOfWork() }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let removals = _PendingHealthRemovals()
        let queue = SerialTaskQueue()

        HealthSync.delete(entry, from: health, removals: removals, on: queue)

        try await queue.enqueue { }
        #expect(removals.identifiers.isEmpty)
    }

    // The app ended before the change's job could find that nothing was ever written.
    @Test func theFirstGrantMakesTheRemovalsWaitingAndThenWritesTheirMigrainesToo() async throws {
        let calls = Mutex<[Call]>([])
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { true }.eraseToAnyUnitOfWork() }
            .requestAuthorization().willProduce { DeferredTask { }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.delete(entry.id)) } }.eraseToAnyUnitOfWork() }
            .save(.any).willProduce { entry in DeferredTask { calls.withLock { $0.append(.save(entry)) } }.eraseToAnyUnitOfWork() }
        let waiting = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_340_000))
        let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_349_320))
        let log = MockMigraineLogStore()
        given(log).entries(in: .any).willProduce { _ in DeferredTask { [waiting, kept] }.eraseToAnyUnitOfWork() }
        let unkept = UnkeptMigraines()
        unkept.insert(kept)
        let removals = _PendingHealthRemovals()
        removals.insert(waiting.id)
        let queue = SerialTaskQueue()
        let expected = [Call.delete(waiting.id), .save(waiting), .save(kept)]

        HealthSync.keep(kept, migraineLog: log, health: health, records: HealthSyncRecords(unkept: unkept, removals: removals), on: queue)

        try await queue.enqueue { }
        let actual = calls.withLock { $0 }
        #expect(actual == expected)
        #expect(removals.identifiers.isEmpty)
    }

    @Test func aCatchUpStopsAtTheFirstRemovalRefusedForWantOfAccessAndKeepsThemAll() async throws {
        let health = MockHealthService()
        given(health)
            .needsAuthorization().willProduce { DeferredTask { false }.eraseToAnyUnitOfWork() }
            .delete(.any).willProduce { _ in DeferredTask { throw HealthServiceError.notAuthorized }.eraseToAnyUnitOfWork() }
        let removals = _PendingHealthRemovals()
        let expected: Set = [UUID(), UUID(), UUID()]
        for identifier in expected {
            removals.insert(identifier)
        }
        let queue = SerialTaskQueue()

        HealthSync.catchUp(
            migraineLog: MockMigraineLogStore(), health: health, clock: MockWallClock(),
            records: HealthSyncRecords(unkept: UnkeptMigraines(), removals: removals), on: queue
        )

        try await queue.enqueue { }
        #expect(removals.identifiers == expected)
        verify(health).delete(.any).called(.once)
        verify(health).save(.any).called(.never)
    }
}

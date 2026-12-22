import Afluent
import AfluentTesting
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import PressureHistory
import Testing

// When a pass runs and stops: its caller's cancellation, and one pass at a time. The real sync and
// its state in memory, over mocked stores that hold nothing to send, a mocked data key store and a
// mocked iCloud zone whose fetch waits on a SingleValueSubject the test sends, so a pass stands
// where the test wants it.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncScheduleTests {
    @Test func aRunningPassCancelledByItsCallerThrowsCancellationErrorAndSendsNothing() async throws {
        let reached = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    try? reached.send()
                    try await release.execute()
                    return FetchedChanges(records: [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([DataKey()])
        let history = MockPressureHistoryStore()
        given(history).markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log).markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }

        await #expect(throws: CancellationError.self) {
            try await withTestContainer {
                Container.recordSync.register { sync }
                Container.dataKeyStore.register { dataKeys }
                Container.pressureHistoryStore.register { history }
                Container.migraineLogStore.register { log }
                Container.hunchStore.useProduction()
                Container.syncStateStore.useProduction()
                Container.deviceSync.useProduction()
                let sut = Container.deviceSync()
                let pass = Task { try await sut.run().execute() }
                try await reached.execute()
                pass.cancel()
                _ = try await pass.value
            }
        }

        verify(sync).send(.any, systemFields: .any, from: .any).called(.never)
        verify(log).unsyncedRecords(limit: .any).called(.never)
    }

    @Test func aPassCancelledWhileWaitingItsTurnNeverRuns() async throws {
        let reached = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let fetches = LockIsolated(0)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                let fetch = fetches.withValue { count in
                    count += 1
                    return count
                }
                return DeferredTask<FetchedChanges> {
                    if fetch == 1 {
                        try? reached.send()
                        try await release.execute()
                    }
                    return FetchedChanges(records: [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([DataKey()])
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expectedFirst = SyncStatus.syncing
        let expectedFetches = 1

        let (actualFirst, secondResult) = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            let first = Task { try await Container.deviceSync().run().execute() }
            try await reached.execute()
            let second = Task { try await Container.deviceSync().run().execute() }
            // Waits for the second pass to stand in the queue, as far as anything outside the sync
            // can tell: until a turn it took would have asked for the account, which it must not
            // have, so the wait runs out. Cancelled before it was queued, it would end without
            // asking too, so this narrows the case rather than proving it.
            _ = try? await wait(until: fetches.value > 1, timeout: .milliseconds(200))
            second.cancel()
            try release.send()
            return (try await first.value, await second.result)
        }

        #expect(actualFirst == expectedFirst)
        #expect(throws: CancellationError.self) { try secondResult.get() }
        #expect(fetches.value == expectedFetches)
        verify(sync).account().called(.once)
    }

    // Nothing outside the sync can see a pass waiting its turn (a hook for it would be one for
    // tests alone), so the test gives the second pass a bounded time to ask for the account while
    // the first stands in its fetch, and that wait is meant to run out: a second pass that weren't
    // queued asks in microseconds. Only then is the first let go. A pass's own work holds no
    // event before it is queued that a stub could send.
    @Test func aSecondPassStartsOnlyOnceTheFirstHasEnded() async throws {
        let reached = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let calls = LockIsolated<[String]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce {
                DeferredTask<SyncAccount> {
                    calls.withValue { $0.append("account") }
                    return .available(identifier: "person")
                }.eraseToAnyUnitOfWork()
            }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    let first = calls.withValue { calls in
                        calls.append("fetch")
                        return calls.count == 2
                    }
                    if first {
                        try? reached.send()
                        try await release.execute()
                    }
                    return FetchedChanges(records: [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([DataKey()])
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any)
            .willProduce { _ in
                DeferredTask<[MigraineLogRecord]> {
                    calls.withValue { $0.append("send") }
                    return []
                }.eraseToAnyUnitOfWork()
            }
        let expectedCalls = ["account", "fetch", "send", "account", "fetch", "send"]
        let expectedStatuses: [SyncStatus] = [.syncing, .syncing]

        let (actualStatuses, secondCalledMeanwhile) = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            // Each resolves the sync itself, as the app's triggers and Settings do: one queue
            // only while the factory keeps one sync.
            let first = Task { try await Container.deviceSync().run().execute() }
            try await reached.execute()
            let second = Task { try await Container.deviceSync().run().execute() }
            let secondCalledMeanwhile = (try? await wait(until: calls.value.count > 2, timeout: .milliseconds(200))) != nil
            try release.send()
            return ([try await first.value, try await second.value], secondCalledMeanwhile)
        }

        #expect(!secondCalledMeanwhile)
        #expect(actualStatuses == expectedStatuses)
        #expect(calls.value == expectedCalls)
    }

    // Off cancels the pass that runs, so it takes effect at once, and runs to its end though its
    // caller (Settings, left mid-change) stops waiting for it. The running pass's cancellation is
    // sent from off's own work once off is queued, so the test cancels off's caller only after.
    @Test func turningOffStopsTheRunningPassAndTakesEffectThoughItsCallerStopsWaiting() async throws {
        let reached = SingleValueSubject<Void>()
        let release = SingleValueSubject<Void>()
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    try? reached.send()
                    try await release.execute()
                    return FetchedChanges(records: [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([DataKey()])
        let history = MockPressureHistoryStore()
        given(history).markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log).markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let expectedStatus = SyncStatus.off
        let expectedEnabled = false

        let (firstResult, offResult, actualStatus, actualEnabled) = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            let updates = Container.deviceSync().statusUpdates()
            let first = Task { try await Container.deviceSync().run().execute() }
            try await reached.execute()
            let off = Task { try await Container.deviceSync().setEnabled(false).execute() }
            let firstResult = await first.result
            off.cancel()
            let offResult = await off.result
            var statuses = updates.makeAsyncIterator()
            let actualStatus = await statuses.next()
            let written = try #require(try Container.syncStateStore().read())
            let actualEnabled = try PropertyListDecoder().decode(SyncState.self, from: written).enabled
            return (firstResult, offResult, actualStatus, actualEnabled)
        }

        #expect(throws: CancellationError.self) { try firstResult.get() }
        #expect(throws: CancellationError.self) { try offResult.get() }
        #expect(actualStatus == expectedStatus)
        #expect(actualEnabled == expectedEnabled)
        verify(sync).stop().called(.once)
    }

    // A pass that ends tells where syncing stands to every reader of the updates, and the status
    // keeps it.
    @Test func eachPassThatEndsTellsWhereSyncingStands() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([])
        let expected = SyncStatus.waitingForKey

        let (actualUpdate, actualStatus) = try await withTestContainer {
            Container.recordSync.register { MockRecordSync() }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            var updates = sut.statusUpdates().makeAsyncIterator()
            _ = try await sut.run().execute()
            return (await updates.next(), sut.status)
        }

        #expect(actualUpdate == expected)
        #expect(actualStatus == expected)
    }
}

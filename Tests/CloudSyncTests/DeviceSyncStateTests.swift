import Afluent
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import PressureHistory
import Testing

// What a pass keeps in the sync's state, how it sends in rounds, and what the sync says it last
// found: the real sync over a mocked state store that keeps what was written, mocked stores, a
// mocked data key store and a mocked iCloud zone.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncStateTests {
    // What was fetched for one account may be another's once the account changed under the pass:
    // the pass forgets the engine's state and the records waiting, and fetches again from nothing.
    @Test func anAccountChangeForgetsTheEngineStateAndTheRecordsWaiting() async throws {
        let waiting = CloudRecord(name: "waiting", layout: 1, keyIdentifier: Data([7]), payload: Data([1]))
        var before = SyncState()
        before.account = "person"
        before.engineState = Data("old".utf8)
        before.inbox = [waiting]
        let encoded = try PropertyListEncoder().encode(before)
        let written = LockIsolated<Data?>(encoded)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let fetches = LockIsolated(0)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                fetches.withValue { $0 += 1 }
                let first = fetches.value == 1
                return DeferredTask<FetchedChanges> {
                    if first { throw RecordSyncError.accountChanged }
                    return FetchedChanges(records: [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([DataKey()])
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
        let history = MockPressureHistoryStore()
        given(history).unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log).unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expectedState: Data? = nil
        let expectedInbox: [CloudRecord] = []

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }
        let after = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value))

        #expect(actual == .syncing)
        #expect(after.engineState == expectedState)
        #expect(after.inbox == expectedInbox)
        verify(sync).fetchChanges(from: .value(nil)).called(.once)
    }

    // Turned off and on again, the sync takes the account signed in now as one that may never have
    // held this device's records: it starts the engine's state and the records waiting again.
    @Test func takingAnAccountStartsTheEngineStateAndTheRecordsWaitingAgain() async throws {
        let waiting = CloudRecord(name: "waiting", layout: 1, keyIdentifier: Data([7]), payload: Data([1]))
        var before = SyncState()
        before.engineState = Data("old".utf8)
        before.inbox = [waiting]
        let encoded = try PropertyListEncoder().encode(before)
        let written = LockIsolated<Data?>(encoded)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([DataKey()])
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expectedState: Data? = nil
        let expectedInbox: [CloudRecord] = []

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }
        let after = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value))

        #expect(actual == .syncing)
        #expect(after.account == "person")
        #expect(after.engineState == expectedState)
        #expect(after.inbox == expectedInbox)
        verify(sync).fetchChanges(from: .value(nil)).called(.once)
    }

    // A send of more than a round holds goes out in rounds, the entries first and the readings in
    // what is left of the round, each round from the state the last one left, and the state of the
    // last kept for the next pass.
    @Test func recordsGoOutInRoundsFromTheStateEachLeaves() async throws {
        let dataKey = DataKey()
        let entry = MigraineLogRecord(name: "entry", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1]))
        let first = PressureHistoryRecord(name: "first", kind: .reading, hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([2]))
        let second = PressureHistoryRecord(name: "second", kind: .reading, hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([3]))
        let written = LockIsolated<Data?>(nil)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let sends = LockIsolated(0)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: Data("fetched".utf8)) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                sends.withValue { $0 += 1 }
                let round = sends.value
                return DeferredTask<SentChanges> {
                    SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: Data("round \(round)".utf8))
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let readingRounds = LockIsolated(0)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in
                readingRounds.withValue { $0 += 1 }
                let round = readingRounds.value
                return DeferredTask<[PressureHistoryRecord]> { round == 1 ? [first] : round == 2 ? [second] : [] }.eraseToAnyUnitOfWork()
            }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let entryRounds = LockIsolated(0)
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in
                entryRounds.withValue { $0 += 1 }
                let round = entryRounds.value
                return DeferredTask<[MigraineLogRecord]> { round == 1 ? [entry] : [] }.eraseToAnyUnitOfWork()
            }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let expectedState = Data("round 2".utf8)

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }
        let after = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value))

        #expect(actual == .syncing)
        #expect(after.engineState == expectedState)
        verify(history).unsyncedRecords(limit: .value(399)).called(.once)
        verify(sync).send(.any, systemFields: .any, from: .value(Data("fetched".utf8))).called(.once)
        verify(sync).send(.any, systemFields: .any, from: .value(Data("round 1".utf8))).called(.once)
        verify(sync).send(.any, systemFields: .any, from: .any).called(2)
    }

    // iCloud's version of an entry under a key this device doesn't hold yet waits with the records
    // fetched, and a conflict iCloud keeps answering is sent again once, not forever.
    @Test func aConflictUnderAKeyNotHeldWaitsAndIsRetriedOnce() async throws {
        let dataKey = DataKey()
        let entry = MigraineLogRecord(name: "entry", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1]))
        let iCloudVersion = CloudRecord(name: "entry", layout: 1, keyIdentifier: Data([7]), payload: Data([2]))
        let written = LockIsolated<Data?>(nil)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { _, _, _ in
                DeferredTask<SentChanges> { SentChanges(saved: [], conflicts: [iCloudVersion], failures: [], state: nil) }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
            .dataKey(identifiedBy: .value(Data([7]))).willThrow(DataKeyError.missing)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [entry] }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let expectedInbox = [iCloudVersion]

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }
        let after = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value))

        #expect(actual == .syncing)
        #expect(after.inbox == expectedInbox)
        verify(sync).send(.any, systemFields: .any, from: .any).called(2)
        verify(log).receive(.any).called(.never)
    }

    // A send that fails after iCloud answered with its version of an entry keeps that version
    // waiting all the same, for the next pass.
    @Test func aConflictInASendThatFailsStillWaitsForTheNextPass() async throws {
        let dataKey = DataKey()
        let entry = MigraineLogRecord(name: "entry", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1]))
        let iCloudVersion = CloudRecord(name: "entry", layout: 1, keyIdentifier: Data([7]), payload: Data([2]))
        let written = LockIsolated<Data?>(nil)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { _, _, _ in
                DeferredTask<SentChanges> {
                    SentChanges(saved: [], conflicts: [iCloudVersion], failures: [.networkFailure], state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
            .dataKey(identifiedBy: .value(Data([7]))).willThrow(DataKeyError.missing)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [entry] }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let expectedInbox = [iCloudVersion]

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }
        let after = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value))

        #expect(actual == .notSyncing(.offline))
        #expect(after.inbox == expectedInbox)
    }

    // An hourly summary another device sent is kept as a summary.
    @Test func aSummaryThatArrivesIsKeptAsASummary() async throws {
        let dataKey = DataKey()
        let payload = try SyncEnvelope.seal(Data([4, 5]), kind: .hourly, hour: 12, name: "summary", with: dataKey)
        let arrived = CloudRecord(name: "summary", layout: 1, keyIdentifier: dataKey.identifier, payload: payload)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [arrived], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .receive(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expected = [PressureHistoryRecord(name: "summary", kind: .hourly, hour: 12, keyIdentifier: dataKey.identifier, sealed: Data([4, 5]))]

        _ = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }

        verify(history).receive(.value(expected)).called(.once)
    }

    // A cancellation the pass meets on the way is the caller's, not a status.
    @Test func aCancellationDuringAPassThrowsCancellationError() async throws {
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in DeferredTask<FetchedChanges> { throw CancellationError() }.eraseToAnyUnitOfWork() }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([DataKey()])
        let history = MockPressureHistoryStore()
        given(history).markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log).markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }

        func pass() async throws {
            _ = try await withTestContainer {
                Container.recordSync.register { sync }
                Container.dataKeyStore.register { dataKeys }
                Container.pressureHistoryStore.register { history }
                Container.migraineLogStore.register { log }
                Container.hunchStore.useProduction()
                Container.syncStateStore.useProduction()
                Container.deviceSync.useProduction()
                return try await Container.deviceSync().run().execute()
            }
        }

        await #expect(throws: CancellationError.self) { try await pass() }
    }

    // The switch says why when its word can't be kept, and syncs nothing.
    @Test func aSwitchWhoseStateCannotBeWrittenSaysUnavailable() async throws {
        let state = MockSyncStateStore()
        given(state)
            .read().willReturn(nil)
            .write(.any).willThrow(SyncStateStoreError.cannotWrite)
        let sync = MockRecordSync()
        given(sync).stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([DataKey()])
        let expected = SyncStatus.notSyncing(.unavailable)

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().setEnabled(true).execute()
        }

        #expect(actual == expected)
        verify(sync).account().called(.never)
    }

    // Settings reads what the last pass found, and nothing before the first.
    @Test func theStatusIsWhatTheLastPassFound() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([])
        let expected = SyncStatus.waitingForKey

        let (before, after) = try await withTestContainer {
            Container.recordSync.register { MockRecordSync() }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            let before = sut.status
            _ = try await sut.run().execute()
            return (before, sut.status)
        }

        #expect(before == nil)
        #expect(after == expected)
    }

    // The engine fetches on its own during a send, and the state the send leaves covers what it
    // fetched: that state is written only in the same write as those records, waiting in the
    // inbox, so an app ended before a store keeps them loses none.
    @Test func whatTheEngineFetchedDuringASendIsWrittenWithTheStateThatCoversIt() async throws {
        let dataKey = DataKey()
        let entry = MigraineLogRecord(name: "entry", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1]))
        let fetched = CloudRecord(name: "fetched", layout: 1, keyIdentifier: Data([7]), payload: Data([2]))
        let readable = CloudRecord(
            name: "readable",
            layout: SyncEnvelope.layout,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(Data([3]), kind: .entry, hour: 4, name: "readable", with: dataKey)
        )
        var before = SyncState()
        before.account = "person"
        before.engineState = Data("1".utf8)
        let encoded = try PropertyListEncoder().encode(before)
        let writes = LockIsolated<[Data]>([encoded])
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { writes.value.last }
            .write(.any).willProduce { data in writes.withValue { $0.append(data) } }
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    SentChanges(saved: records.map(\.name), conflicts: [], failures: [], fetched: [fetched, readable], state: Data("2".utf8))
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
            .dataKey(identifiedBy: .value(Data([7]))).willThrow(DataKeyError.missing)
        let history = MockPressureHistoryStore()
        given(history)
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let sent = LockIsolated(false)
        let log = MockMigraineLogStore()
        given(log)
            .unsyncedRecords(limit: .any).willProduce { _ in
                DeferredTask<[MigraineLogRecord]> { sent.value ? [] : [entry] }.eraseToAnyUnitOfWork()
            }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> { sent.setValue(true) }.eraseToAnyUnitOfWork() }
            .receive(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let expectedStatus = SyncStatus.syncing
        let expectedFirstInbox = [fetched, readable]
        let expectedInbox = [fetched]
        let expectedReceived = [MigraineLogRecord(name: "readable", hour: 4, keyIdentifier: dataKey.identifier, sealed: Data([3]))]

        let actualStatus = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }
        let written = try writes.value.dropFirst().map { try PropertyListDecoder().decode(SyncState.self, from: $0) }
        let coveringWrites = written.filter { $0.engineState == Data("2".utf8) }

        #expect(actualStatus == expectedStatus)
        #expect(coveringWrites.first?.inbox == expectedFirstInbox)
        #expect(coveringWrites.last?.inbox == expectedInbox)
        #expect(coveringWrites.allSatisfy { $0.inbox.contains(fetched) })
        verify(log).receive(.value(expectedReceived)).called(.once)
    }

    // The engine found the zone deleted during a send: every record is marked unsynced, and none
    // marked as sent, as what was saved may have gone with the zone.
    @Test func aZoneFoundDeletedDuringASendMarksEveryRecordUnsyncedAndNoneSent() async throws {
        let dataKey = DataKey()
        let entry = MigraineLogRecord(name: "entry", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1]))
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    SentChanges(saved: records.map(\.name), conflicts: [], failures: [], zoneDeleted: true, state: Data("2".utf8))
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [entry] }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        var before = SyncState()
        before.account = "person"
        let encoded = try PropertyListEncoder().encode(before)
        let written = LockIsolated<Data?>(encoded)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let expectedStatus = SyncStatus.syncing
        let expectedState = Data("2".utf8)

        let actualStatus = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }
        let actualState = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value)).engineState

        #expect(actualStatus == expectedStatus)
        #expect(actualState == expectedState)
        verify(history).markAllUnsynced().called(.once)
        verify(log).markAllUnsynced().called(.once)
        verify(log).markSynced(.value([entry])).called(.never)
    }

    // The zone went: every record is marked unsynced before the state that found it is written,
    // so a store that can't be marked leaves the state as it was, and the next pass finds the zone
    // gone again rather than sending nothing.
    @Test(arguments: [false, true])
    func aDeletedZoneMarksEveryRecordUnsyncedBeforeTheStateThatFoundItIsWritten(markingFails: Bool) async throws {
        var before = SyncState()
        before.account = "person"
        before.engineState = Data("1".utf8)
        let events = LockIsolated<[String]>([])
        let encoded = try PropertyListEncoder().encode(before)
        let written = LockIsolated<Data?>(encoded)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in
                let engineState = (try? PropertyListDecoder().decode(SyncState.self, from: data))?.engineState
                events.withValue { $0.append("write \(engineState.flatMap { String(bytes: $0, encoding: .utf8) } ?? "none")") }
                written.setValue(data)
            }
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: true, state: Data("2".utf8)) }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([DataKey()])
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce {
                DeferredTask<Void> {
                    events.withValue { $0.append("history unsynced") }
                    if markingFails { throw PressureHistoryError.cannotSave }
                }.eraseToAnyUnitOfWork()
            }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> { events.withValue { $0.append("log unsynced") } }.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expectedStatus: SyncStatus = markingFails ? .notSyncing(.unavailable) : .syncing
        let expectedEvents = markingFails ? ["history unsynced"] : ["history unsynced", "log unsynced", "write 2", "write 2"]
        let expectedState = markingFails ? Data("1".utf8) : Data("2".utf8)

        let actualStatus = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }
        let actualState = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value)).engineState

        #expect(actualStatus == expectedStatus)
        #expect(events.value == expectedEvents)
        #expect(actualState == expectedState)
    }
}

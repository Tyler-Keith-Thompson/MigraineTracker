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

// What the person sees of each way a pass can fail, and what the device keeps meanwhile: the real
// sync over mocked stores, a mocked data key store and a mocked iCloud zone, each stub failing where
// the test says. Every failure leaves the device working on its own and the records it hadn't sent
// unsynced, for a later pass.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncFailureTests {
    enum Stage: String, CaseIterable, Sendable {
        case account, fetch, send
    }

    @Test(arguments: Stage.allCases, [
        (RecordSyncError.networkFailure, SyncStatus.notSyncing(.offline)),
        (RecordSyncError.quotaExceeded, SyncStatus.notSyncing(.iCloudFull)),
        (RecordSyncError.notAuthenticated, SyncStatus.noAccount),
        // Signed in still, as while the person enters their password again: not "no account".
        (RecordSyncError.accountTemporarilyUnavailable, SyncStatus.notSyncing(.unavailable)),
        (RecordSyncError.failure, SyncStatus.notSyncing(.unavailable))
    ])
    func aFailureOfICloudEndsThePassSayingWhy(stage: Stage, failure: (error: RecordSyncError, status: SyncStatus)) async throws {
        let dataKey = DataKey()
        let entry = MigraineLogRecord(name: "entry", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1, 2, 3]))
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce {
                DeferredTask<SyncAccount> {
                    guard stage != .account else { throw failure.error }
                    return .available(identifier: "person")
                }.eraseToAnyUnitOfWork()
            }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    guard stage != .fetch else { throw failure.error }
                    return FetchedChanges(records: [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { _, _, _ in
                DeferredTask<SentChanges> { throw failure.error }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [entry] }.eraseToAnyUnitOfWork() }

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }

        #expect(actual == failure.status)
        verify(log).markSynced(.any).called(.never)
    }

    /// The store call a pass meets that fails.
    enum StoreCall: String, CaseIterable, Sendable {
        /// Marking every record unsynced for an account taken for the first time.
        case markAllUnsynced
        /// Keeping a reading that arrived.
        case receive
        /// Reading what to send.
        case unsyncedRecords
        /// Marking what iCloud saved.
        case markSynced
        /// Marking every record unsynced once the zone is found deleted.
        case markAllUnsyncedAfterZoneDeleted
    }

    // A store that fails (before the first unlock, say, or a full disk) ends the pass with iCloud
    // out of reach for now, the device working on its own, and nothing marked as sent that iCloud
    // didn't save.
    @Test(arguments: StoreCall.allCases)
    func aStoreThatFailsEndsThePassUnavailableAndMarksNothingUnsent(failing: StoreCall) async throws {
        let dataKey = DataKey()
        let entry = MigraineLogRecord(name: "entry", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1, 2, 3]))
        let reading = PressureHistoryRecord(name: "reading", kind: .reading, hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([4]))
        let arrived = CloudRecord(
            name: "arrived",
            layout: SyncEnvelope.layout,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(Data([5]), kind: .reading, hour: 2, name: "arrived", with: dataKey)
        )
        var before = SyncState()
        before.account = failing == .markAllUnsynced ? nil : "person"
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
                DeferredTask<FetchedChanges> {
                    FetchedChanges(
                        records: failing == .receive ? [arrived] : [],
                        zoneDeleted: failing == .markAllUnsyncedAfterZoneDeleted,
                        state: nil
                    )
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> { SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil) }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce {
                DeferredTask<Void> {
                    guard failing != .markAllUnsynced, failing != .markAllUnsyncedAfterZoneDeleted else { throw PressureHistoryError.cannotSave }
                }.eraseToAnyUnitOfWork()
            }
            .receive(.any).willProduce { _ in DeferredTask<Void> { throw PressureHistoryError.cannotSave }.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in
                DeferredTask<[PressureHistoryRecord]> {
                    guard failing != .unsyncedRecords else { throw PressureHistoryError.cannotFetch }
                    return [reading]
                }.eraseToAnyUnitOfWork()
            }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> { throw PressureHistoryError.cannotSave }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [entry] }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let expected = SyncStatus.notSyncing(.unavailable)
        let sends = failing == .markSynced ? 1 : 0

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

        #expect(actual == expected)
        verify(sync).send(.any, systemFields: .any, from: .any).called(.exactly(sends))
        // Only what was sent and saved is ever marked: the entry and the reading, once iCloud
        // saved both.
        verify(log).markSynced(.any).called(.exactly(sends))
        verify(log).markSynced(.value([entry])).called(.exactly(sends))
        verify(history).markSynced(.value([reading])).called(.exactly(sends))
    }

    @Test(arguments: Stage.allCases)
    func iCloudCancellingThePassThrowsCancellationError(stage: Stage) async throws {
        let dataKey = DataKey()
        let entry = MigraineLogRecord(name: "entry", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1, 2, 3]))
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce {
                DeferredTask<SyncAccount> {
                    guard stage != .account else { throw RecordSyncError.cancelled }
                    return .available(identifier: "person")
                }.eraseToAnyUnitOfWork()
            }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    guard stage != .fetch else { throw RecordSyncError.cancelled }
                    return FetchedChanges(records: [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { _, _, _ in
                DeferredTask<SentChanges> { throw RecordSyncError.cancelled }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [entry] }.eraseToAnyUnitOfWork() }

        await #expect(throws: CancellationError.self) {
            try await withTestContainer {
                Container.recordSync.register { sync }
                Container.dataKeyStore.register { dataKeys }
                Container.pressureHistoryStore.register { history }
                Container.migraineLogStore.register { log }
                Container.hunchStore.useProduction()
                Container.syncStateStore.useProduction()
                Container.deviceSync.useProduction()
                _ = try await Container.deviceSync().run().execute()
            }
        }
    }

    @Test func aSyncStateThatCannotBeReadEndsThePassBeforeICloudIsAsked() async throws {
        let sync = MockRecordSync()
        let state = MockSyncStateStore()
        given(state).read().willThrow(SyncStateStoreError.cannotRead)
        let expected = SyncStatus.notSyncing(.unavailable)

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { MockDataKeyStore() }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }

        #expect(actual == expected)
        verify(sync).account().called(.never)
    }

    @Test func aSyncStateThatCannotBeWrittenEndsThePassBeforeAnythingIsFetched() async throws {
        let sync = MockRecordSync()
        given(sync).account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
        let state = MockSyncStateStore()
        given(state)
            .read().willReturn(nil)
            .write(.any).willThrow(SyncStateStoreError.cannotWrite)
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([DataKey()])
        let history = MockPressureHistoryStore()
        given(history).markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log).markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let expected = SyncStatus.notSyncing(.unavailable)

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

        #expect(actual == expected)
        verify(sync).fetchChanges(from: .any).called(.never)
    }

    // The records fetched are kept with the state that fetched them before the store is asked to
    // keep them, so a store that can't (before the first unlock, say) loses none.
    @Test func aRecordAStoreCannotKeepYetWaitsInTheSyncStateForTheNextPass() async throws {
        let dataKey = DataKey()
        let payload = try SyncEnvelope.seal(Data([1, 2, 3]), kind: .entry, hour: 1, name: "entry", with: dataKey)
        let arrived = CloudRecord(name: "entry", layout: 1, keyIdentifier: dataKey.identifier, payload: payload)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [arrived], zoneDeleted: false, state: Data("1".utf8)) }.eraseToAnyUnitOfWork()
            }
        let written = LockIsolated<Data?>(nil)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let history = MockPressureHistoryStore()
        given(history).markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .receive(.any).willProduce { _ in DeferredTask<Void> { throw MigraineLogError.dataKeyUnavailable }.eraseToAnyUnitOfWork() }
        let expectedStatus = SyncStatus.notSyncing(.unavailable)
        let expectedInbox = [arrived]
        let expectedReceived = [MigraineLogRecord(name: "entry", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1, 2, 3]))]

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
        let actualInbox = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value)).inbox

        #expect(actualStatus == expectedStatus)
        #expect(actualInbox == expectedInbox)
        verify(log).receive(.value(expectedReceived)).called(.once)
    }

    // A record whose payload was changed on the way doesn't open under the key it names: it is
    // dropped, as no later pass would open it either, and the rest are kept.
    @Test func aRecordThatDoesNotOpenUnderAKeyHeldIsDroppedAndTheRestKept() async throws {
        let dataKey = DataKey()
        let good = CloudRecord(
            name: "good",
            layout: SyncEnvelope.layout,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(Data([1]), kind: .entry, hour: 1, name: "good", with: dataKey)
        )
        let moved = CloudRecord(
            name: "moved",
            layout: SyncEnvelope.layout,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(Data([2]), kind: .entry, hour: 1, name: "elsewhere", with: dataKey)
        )
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [good, moved], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
        let written = LockIsolated<Data?>(nil)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .receive(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expectedReceived = [MigraineLogRecord(name: "good", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1]))]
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
        let actualInbox = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value)).inbox

        #expect(actual == .syncing)
        #expect(actualInbox == expectedInbox)
        verify(log).receive(.value(expectedReceived)).called(.once)
    }

    // iCloud saved one record and refused the other: the one saved is marked, and the pass says
    // why the other wasn't.
    @Test func aSendThatSavesSomeRecordsMarksThoseAndSaysWhyTheOthersWerent() async throws {
        let dataKey = DataKey()
        let saved = MigraineLogRecord(name: "saved", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1]))
        let refused = MigraineLogRecord(name: "refused", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([2]))
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { _, _, _ in
                DeferredTask<SentChanges> {
                    SentChanges(saved: ["saved"], conflicts: [], failures: [.quotaExceeded], state: nil)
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
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [saved, refused] }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let expected = SyncStatus.notSyncing(.iCloudFull)

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }

        #expect(actual == expected)
        verify(log).markSynced(.value([saved])).called(.once)
    }

    // The log on disk, as the app keeps it: iCloud failing doesn't touch it, and what wasn't sent
    // goes with the next pass that reaches iCloud.
    @Test func withICloudFailingTheLogStillWorksAndWhatWasNotSentGoesLater() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let offline = LockIsolated(true)
        let sent = LockIsolated<[CloudRecord]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    guard !offline.value else { throw RecordSyncError.networkFailure }
                    sent.withValue { $0 += records }
                    return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let second = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedStatuses: [SyncStatus] = [.notSyncing(.offline), .syncing]
        let expectedEntries = [first, second]
        let expectedSent = 2
        var actualStatuses: [SyncStatus] = []
        var actualEntries: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(directory.appending(path: "PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(directory.appending(path: "MigraineLog.store")) }
                Container.hunchStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                Container.recordSync.register { sync }
                Container.syncStateStore.useProduction()
                Container.deviceSync.useProduction()
                let sut = Container.deviceSync()
                let log = Container.migraineLogStore()
                try await log.append(first).execute()
                actualStatuses.append(try await sut.run().execute())
                try await log.append(second).execute()
                actualEntries = try await log.entries(in: everything).execute()

                offline.setValue(false)
                actualStatuses.append(try await sut.run().execute())
            }
        }

        #expect(actualStatuses == expectedStatuses)
        #expect(actualEntries == expectedEntries)
        #expect(sent.value.count == expectedSent)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

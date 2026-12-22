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

// What a pass does with the person's iCloud account, the data key and the switch in Settings: the
// real sync and its state in memory, over mocked stores that hold nothing to send, a mocked data key
// store and a mocked iCloud zone that holds nothing.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncAccountTests {
    @Test(arguments: [
        (SyncAccount.noAccount, SyncStatus.noAccount),
        (SyncAccount.restricted, SyncStatus.notSyncing(.restricted)),
        (SyncAccount.temporarilyUnavailable, SyncStatus.notSyncing(.unavailable))
    ])
    func anAccountTheAppCannotUseSaysWhyAndFetchesNothing(account: SyncAccount, expected: SyncStatus) async throws {
        let sync = MockRecordSync()
        given(sync).account().willProduce { DeferredTask<SyncAccount> { account }.eraseToAnyUnitOfWork() }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([DataKey()])
        let history = MockPressureHistoryStore()
        let log = MockMigraineLogStore()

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
        verify(sync).fetchChanges(from: .any).called(.never)
        verify(history).markAllUnsynced().called(.never)
    }

    @Test(arguments: [true, false])
    func withNoDataKeyAPassWaitsForOneAndNeverAsksForTheAccount(throwing: Bool) async throws {
        let sync = MockRecordSync()
        let dataKeys = MockDataKeyStore()
        if throwing {
            given(dataKeys).dataKeys().willThrow(DataKeyError.locked)
        } else {
            given(dataKeys).dataKeys().willReturn([])
        }
        let expected = SyncStatus.waitingForKey

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { MockPressureHistoryStore() }
            Container.migraineLogStore.register { MockMigraineLogStore() }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }

        #expect(actual == expected)
        verify(sync).account().called(.never)
    }

    @Test func turnedOffAPassReachesNothingAndOnAgainTakesTheAccountSignedInNow() async throws {
        let account = LockIsolated("person")
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: account.value) }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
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
        let expected: [SyncStatus] = [.syncing, .off, .off, .syncing]

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            var statuses = [try await sut.run().execute()]
            statuses.append(try await sut.setEnabled(false).execute())
            statuses.append(try await sut.run().execute())
            account.setValue("someone else")
            statuses.append(try await sut.setEnabled(true).execute())
            return statuses
        }

        #expect(actual == expected)
        verify(sync).account().called(2)
        verify(sync).stop().called(2)
        verify(history).markAllUnsynced().called(2)
        verify(log).markAllUnsynced().called(2)
    }

    // Signed out and in to another account, the device would otherwise send this person's records
    // to that account's iCloud, and take in its records.
    @Test func anotherAccountThanTheOneSyncedWithStopsTheSyncAndMergesNothing() async throws {
        let account = LockIsolated("person")
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: account.value) }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: Data("1".utf8)) }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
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
        let expected: [SyncStatus] = [.syncing, .notSyncing(.otherAccount), .notSyncing(.otherAccount)]

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            var statuses = [try await sut.run().execute()]
            account.setValue("someone else")
            statuses.append(try await sut.run().execute())
            statuses.append(try await sut.run().execute())
            return statuses
        }

        #expect(actual == expected)
        verify(sync).fetchChanges(from: .any).called(.once)
        verify(sync).stop().called(2)
        verify(history).markAllUnsynced().called(.once)
    }

    // Records go to an account the first time the device syncs with it, which may never have held
    // them; after that, only what changed.
    @Test func theFirstPassWithAnAccountSendsEveryRecordAndALaterOnePicksUpWhereTheLastLeftOff() async throws {
        let state = Data("after the first".utf8)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: state) }.eraseToAnyUnitOfWork()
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

        try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            _ = try await sut.run().execute()
            _ = try await sut.run().execute()
        }

        verify(history).markAllUnsynced().called(.once)
        verify(log).markAllUnsynced().called(.once)
        verify(sync).fetchChanges(from: .value(nil)).called(.once)
        verify(sync).fetchChanges(from: .value(state)).called(.once)
    }

    // What the pass fetched after the account changed may be the other account's: the engine is
    // stopped, its state forgotten, and the pass starts again from the account.
    @Test func anAccountChangeDuringAPassStopsTheEngineAndStartsThePassAgain() async throws {
        let changes = LockIsolated(0)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    let attempt = changes.withValue { count in
                        count += 1
                        return count
                    }
                    guard attempt > 1 else { throw RecordSyncError.accountChanged }
                    return FetchedChanges(records: [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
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
        let expected = SyncStatus.syncing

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
        verify(sync).stop().called(.once)
        verify(sync).fetchChanges(from: .any).called(2)
    }

    @Test func anAccountThatKeepsChangingEndsThePassNotSyncing() async throws {
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { throw RecordSyncError.accountChanged }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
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
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }

        #expect(actual == expected)
        verify(sync).stop().called(2)
        verify(sync).fetchChanges(from: .any).called(2)
    }
}

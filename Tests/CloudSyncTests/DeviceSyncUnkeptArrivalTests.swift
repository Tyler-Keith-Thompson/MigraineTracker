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

// The engine hands back what it fetched once and lives on across the passes of a launch, so what a
// pass took and failed to take in (a store that failed, a state that couldn't be written) is taken
// in by the next pass of the launch, before what that pass takes: the real sync over mocked stores,
// a mocked data key store and a mocked iCloud zone that tells of each change once.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncUnkeptArrivalTests {
    /// The store whose marking fails.
    enum FailingStore: String, CaseIterable, Sendable {
        case history, log
    }

    @Test(arguments: FailingStore.allCases)
    func aZoneDeletionFetchedInAPassWhoseMarkingFailedIsMarkedAndSentByTheNextPass(failing: FailingStore) async throws {
        let dataKey = DataKey()
        let reading = PressureHistoryRecord(name: "reading", kind: .reading, hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1]))
        let entry = MigraineLogRecord(name: "entry", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([2]))
        var before = SyncState()
        before.account = "person"
        let encoded = try PropertyListEncoder().encode(before)
        let written = LockIsolated<Data?>(encoded)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let fetches = LockIsolated(0)
        let sent = LockIsolated<[String]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    let first = fetches.withValue { count in
                        count += 1
                        return count == 1
                    }
                    return FetchedChanges(records: [], zoneDeleted: first, state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    sent.withValue { $0 += records.map(\.name) }
                    return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let broken = LockIsolated(true)
        let unsyncedReadings = LockIsolated<[PressureHistoryRecord]>([])
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce {
                DeferredTask<Void> {
                    guard failing != .history || !broken.value else { throw PressureHistoryError.cannotSave }
                    unsyncedReadings.setValue([reading])
                }.eraseToAnyUnitOfWork()
            }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { unsyncedReadings.value }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { records in
                DeferredTask<Void> { unsyncedReadings.withValue { unsynced in unsynced.removeAll { records.contains($0) } } }.eraseToAnyUnitOfWork()
            }
        let unsyncedEntries = LockIsolated<[MigraineLogRecord]>([])
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce {
                DeferredTask<Void> {
                    guard failing != .log || !broken.value else { throw MigraineLogError.dataKeyUnavailable }
                    unsyncedEntries.setValue([entry])
                }.eraseToAnyUnitOfWork()
            }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { unsyncedEntries.value }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { records in
                DeferredTask<Void> { unsyncedEntries.withValue { unsynced in unsynced.removeAll { records.contains($0) } } }.eraseToAnyUnitOfWork()
            }
        let expectedStatuses: [SyncStatus] = [.notSyncing(.unavailable), .syncing]
        let expectedSent = ["entry", "reading"]

        let actualStatuses = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            let failed = try await sut.run().execute()
            broken.setValue(false)
            return [failed, try await sut.run().execute()]
        }

        #expect(actualStatuses == expectedStatuses)
        #expect(sent.value.sorted() == expectedSent)
    }

    @Test(arguments: FailingStore.allCases)
    func aZoneDeletionASendFoundInAPassWhoseMarkingFailedIsMarkedAndSentByTheNextPass(failing: FailingStore) async throws {
        let dataKey = DataKey()
        let reading = PressureHistoryRecord(name: "reading", kind: .reading, hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([1]))
        let entry = MigraineLogRecord(name: "entry", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([2]))
        let fresh = MigraineLogRecord(name: "fresh", hour: 1, keyIdentifier: dataKey.identifier, sealed: Data([3]))
        var before = SyncState()
        before.account = "person"
        let encoded = try PropertyListEncoder().encode(before)
        let written = LockIsolated<Data?>(encoded)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let sends = LockIsolated<[[String]]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    let first = sends.withValue { sends in
                        sends.append(records.map(\.name).sorted())
                        return sends.count == 1
                    }
                    return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], zoneDeleted: first, state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let broken = LockIsolated(true)
        let unsyncedReadings = LockIsolated<[PressureHistoryRecord]>([])
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce {
                DeferredTask<Void> {
                    guard failing != .history || !broken.value else { throw PressureHistoryError.cannotSave }
                    unsyncedReadings.setValue([reading])
                }.eraseToAnyUnitOfWork()
            }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { unsyncedReadings.value }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { records in
                DeferredTask<Void> { unsyncedReadings.withValue { unsynced in unsynced.removeAll { records.contains($0) } } }.eraseToAnyUnitOfWork()
            }
        // Only the fresh entry is unsynced before the zone goes; the rest iCloud held.
        let unsyncedEntries = LockIsolated<[MigraineLogRecord]>([fresh])
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce {
                DeferredTask<Void> {
                    guard failing != .log || !broken.value else { throw MigraineLogError.dataKeyUnavailable }
                    unsyncedEntries.setValue([entry, fresh])
                }.eraseToAnyUnitOfWork()
            }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { unsyncedEntries.value }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { records in
                DeferredTask<Void> { unsyncedEntries.withValue { unsynced in unsynced.removeAll { records.contains($0) } } }.eraseToAnyUnitOfWork()
            }
        let expectedStatuses: [SyncStatus] = [.notSyncing(.unavailable), .syncing]
        let expectedSends = [["fresh"], ["entry", "fresh", "reading"]]

        let actualStatuses = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            let failed = try await sut.run().execute()
            broken.setValue(false)
            return [failed, try await sut.run().execute()]
        }

        #expect(actualStatuses == expectedStatuses)
        #expect(sends.value == expectedSends)
    }

    @Test func recordsFetchedInAPassWhoseStoreFailedBeforeTheStateWasWrittenAreKeptByTheNextPass() async throws {
        let dataKey = DataKey()
        let arrived = CloudRecord(
            name: "arrived",
            layout: SyncEnvelope.layout,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(Data([5]), kind: .reading, hour: 2, name: "arrived", with: dataKey)
        )
        var before = SyncState()
        before.account = "person"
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
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    let first = fetches.withValue { count in
                        count += 1
                        return count == 1
                    }
                    return FetchedChanges(records: first ? [arrived] : [], zoneDeleted: first, state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let broken = LockIsolated(true)
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce {
                DeferredTask<Void> {
                    guard !broken.value else { throw PressureHistoryError.cannotSave }
                }.eraseToAnyUnitOfWork()
            }
            .receive(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expectedStatuses: [SyncStatus] = [.notSyncing(.unavailable), .syncing]
        let expectedReceived = [PressureHistoryRecord(name: "arrived", kind: .reading, hour: 2, keyIdentifier: dataKey.identifier, sealed: Data([5]))]

        let actualStatuses = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            let failed = try await sut.run().execute()
            broken.setValue(false)
            return [failed, try await sut.run().execute()]
        }

        #expect(actualStatuses == expectedStatuses)
        verify(history).receive(.value(expectedReceived)).called(.once)
    }

    @Test func recordsFetchedInAPassWhoseStateCouldNotBeWrittenAreKeptByTheNextPass() async throws {
        let dataKey = DataKey()
        let arrived = CloudRecord(
            name: "arrived",
            layout: SyncEnvelope.layout,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(Data([5]), kind: .reading, hour: 2, name: "arrived", with: dataKey)
        )
        var before = SyncState()
        before.account = "person"
        let encoded = try PropertyListEncoder().encode(before)
        let written = LockIsolated<Data?>(encoded)
        let broken = LockIsolated(true)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in
                guard !broken.value else { throw SyncStateStoreError.cannotWrite }
                written.setValue(data)
            }
        let fetches = LockIsolated(0)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    let first = fetches.withValue { count in
                        count += 1
                        return count == 1
                    }
                    return FetchedChanges(records: first ? [arrived] : [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let history = MockPressureHistoryStore()
        given(history)
            .receive(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log).unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expectedStatuses: [SyncStatus] = [.notSyncing(.unavailable), .syncing]
        let expectedReceived = [PressureHistoryRecord(name: "arrived", kind: .reading, hour: 2, keyIdentifier: dataKey.identifier, sealed: Data([5]))]

        let actualStatuses = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            let failed = try await sut.run().execute()
            broken.setValue(false)
            return [failed, try await sut.run().execute()]
        }

        #expect(actualStatuses == expectedStatuses)
        verify(history).receive(.value(expectedReceived)).called(.once)
    }

    // What came before the deletion was the old zone's: kept first, then every record is marked
    // unsynced, so the records it holds go to the zone made again.
    @Test func recordsAnEarlierPassTookAreKeptBeforeADeletionTheNextPassTakesIsMarked() async throws {
        let dataKey = DataKey()
        let arrived = CloudRecord(
            name: "arrived",
            layout: SyncEnvelope.layout,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(Data([5]), kind: .reading, hour: 2, name: "arrived", with: dataKey)
        )
        var before = SyncState()
        before.account = "person"
        let encoded = try PropertyListEncoder().encode(before)
        let written = LockIsolated<Data?>(encoded)
        let broken = LockIsolated(true)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in
                guard !broken.value else { throw SyncStateStoreError.cannotWrite }
                written.setValue(data)
            }
        let fetches = LockIsolated(0)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    let count = fetches.withValue { count in
                        count += 1
                        return count
                    }
                    return FetchedChanges(records: count == 1 ? [arrived] : [], zoneDeleted: count == 2, state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let events = LockIsolated<[String]>([])
        let history = MockPressureHistoryStore()
        given(history)
            .markAllUnsynced().willProduce { DeferredTask<Void> { events.withValue { $0.append("markAllUnsynced") } }.eraseToAnyUnitOfWork() }
            .receive(.any).willProduce { records in
                DeferredTask<Void> { events.withValue { $0 += records.map { "receive \($0.name)" } } }.eraseToAnyUnitOfWork()
            }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expectedStatuses: [SyncStatus] = [.notSyncing(.unavailable), .syncing]
        let expectedEvents = ["receive arrived", "markAllUnsynced"]

        let actualStatuses = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            let failed = try await sut.run().execute()
            broken.setValue(false)
            return [failed, try await sut.run().execute()]
        }

        #expect(actualStatuses == expectedStatuses)
        #expect(events.value == expectedEvents)
    }

    // Turning the sync off and on takes the account signed in now, with an empty inbox: what an
    // earlier pass took may be another account's, and is never kept.
    @Test func turningTheSyncOffDropsWhatAnEarlierPassTookAndDidNotKeep() async throws {
        let dataKey = DataKey()
        let arrived = CloudRecord(
            name: "arrived",
            layout: SyncEnvelope.layout,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(Data([5]), kind: .reading, hour: 2, name: "arrived", with: dataKey)
        )
        var before = SyncState()
        before.account = "person"
        let encoded = try PropertyListEncoder().encode(before)
        let written = LockIsolated<Data?>(encoded)
        let broken = LockIsolated(true)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in
                guard !broken.value else { throw SyncStateStoreError.cannotWrite }
                written.setValue(data)
            }
        let fetches = LockIsolated(0)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    let first = fetches.withValue { count in
                        count += 1
                        return count == 1
                    }
                    return FetchedChanges(records: first ? [arrived] : [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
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
        let expectedStatuses: [SyncStatus] = [.notSyncing(.unavailable), .off, .syncing]

        let actualStatuses = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            let failed = try await sut.run().execute()
            broken.setValue(false)
            let off = try await sut.setEnabled(false).execute()
            return [failed, off, try await sut.setEnabled(true).execute()]
        }

        #expect(actualStatuses == expectedStatuses)
        verify(history).receive(.any).called(.never)
    }

    // The account changed under the pass: what an earlier pass took may be the account before's,
    // and is never kept.
    @Test func anAccountChangeDropsWhatAnEarlierPassTookAndDidNotKeep() async throws {
        let dataKey = DataKey()
        let arrived = CloudRecord(
            name: "arrived",
            layout: SyncEnvelope.layout,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(Data([5]), kind: .reading, hour: 2, name: "arrived", with: dataKey)
        )
        var before = SyncState()
        before.account = "person"
        let encoded = try PropertyListEncoder().encode(before)
        let written = LockIsolated<Data?>(encoded)
        let broken = LockIsolated(true)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in
                guard !broken.value else { throw SyncStateStoreError.cannotWrite }
                written.setValue(data)
            }
        let fetches = LockIsolated(0)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    let count = fetches.withValue { count in
                        count += 1
                        return count
                    }
                    guard count != 2 else { throw RecordSyncError.accountChanged }
                    return FetchedChanges(records: count == 1 ? [arrived] : [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let history = MockPressureHistoryStore()
        given(history)
            .receive(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log).unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expectedStatuses: [SyncStatus] = [.notSyncing(.unavailable), .syncing]

        let actualStatuses = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()
            let failed = try await sut.run().execute()
            broken.setValue(false)
            return [failed, try await sut.run().execute()]
        }

        #expect(actualStatuses == expectedStatuses)
        verify(history).receive(.any).called(.never)
    }
}

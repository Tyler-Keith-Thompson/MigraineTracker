import Afluent
import BarometerService
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import PressureHistory
import Testing

// What a send does when iCloud holds another version of a record, and when the zone went: the real
// sync over the device's real stores on disk, in a directory of its own under the temporary
// directory, removed in a `defer` however the test ends, then checked gone; a mocked data key store
// and a mocked iCloud zone that answers as each test says.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncConflictTests {
    // A reading never changes once kept, so iCloud holding one by its name holds this one.
    @Test func aReadingICloudAlreadyHoldsIsMarkedSyncedAndNotSentAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> { SentChanges(saved: [], conflicts: records, failures: [], state: nil) }.eraseToAnyUnitOfWork()
            }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let expected: [PressureHistoryRecord] = []
        var actual: [PressureHistoryRecord] = []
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
                try await Container.pressureHistoryStore().append([reading]).execute()

                _ = try await Container.deviceSync().run().execute()
                actual = try await Container.pressureHistoryStore().unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actual == expected)
        verify(sync).send(.any, systemFields: .any, from: .any).called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Another device changed the entry later: its version comes back as the conflict, and this
    // device takes it.
    @Test func anEntryICloudHoldsALaterVersionOfTakesThatVersion() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let iCloudVersion = LockIsolated<CloudRecord?>(nil)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    guard let held = iCloudVersion.value else {
                        return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil)
                    }
                    return SentChanges(saved: [], conflicts: [held], failures: [], state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let later = Triggers([.skippedMeal])
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedEntries = [entry.replacingTriggers(with: later)]
        let expectedUnsynced: [MigraineLogRecord] = []
        var actualEntries: [MigraineEntry] = []
        var actualUnsynced: [MigraineLogRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            // The other device's store, which seals its later version.
            let otherDevice = directory.appending(path: "Other/MigraineLog.store")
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
                let log = Container.migraineLogStore()
                try await log.append(entry).execute()
                _ = try await Container.deviceSync().run().execute()
                try await log.updateTriggers(of: entry, to: Triggers([.stress])).execute()
                // The other device's change, made after this one's: its record, as iCloud holds it.
                let other = Container.migraineLogFileStore(otherDevice)
                try await other.receive(try await log.unsyncedRecords(limit: 10).execute()).execute()
                try await other.updateTriggers(of: entry, to: later).execute()
                let changed = try #require(try await other.unsyncedRecords(limit: 10).execute().first)
                let payload = try SyncEnvelope.seal(
                    changed.sealed,
                    kind: .entry,
                    hour: changed.hour,
                    name: changed.name,
                    with: dataKey
                )
                let record = CloudRecord(
                    name: changed.name,
                    layout: SyncEnvelope.layout,
                    keyIdentifier: changed.keyIdentifier,
                    payload: payload
                )
                iCloudVersion.setValue(record)

                _ = try await Container.deviceSync().run().execute()
                actualEntries = try await log.entries(in: everything).execute()
                actualUnsynced = try await log.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actualEntries == expectedEntries)
        #expect(actualUnsynced == expectedUnsynced)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // iCloud holds an earlier version: this device keeps its own and sends it again, in that
    // version's place.
    @Test func anEntryICloudHoldsAnEarlierVersionOfIsSentAgainInItsPlace() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let earlier = LockIsolated<CloudRecord?>(nil)
        let sends = LockIsolated<[[CloudRecord]]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    sends.withValue { $0.append(records) }
                    // The first send of the edit conflicts with the earlier version; the next,
                    // carrying what iCloud told of it, goes in its place.
                    guard let held = earlier.value else {
                        return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil)
                    }
                    earlier.setValue(nil)
                    return SentChanges(saved: [], conflicts: [held], failures: [], state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let triggers = Triggers([.caffeine])
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedEntries = [entry.replacingTriggers(with: triggers)]
        let expectedSends = 3
        let expectedUnsynced: [MigraineLogRecord] = []
        var actualEntries: [MigraineEntry] = []
        var actualUnsynced: [MigraineLogRecord] = []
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
                let log = Container.migraineLogStore()
                try await log.append(entry).execute()
                _ = try await Container.deviceSync().run().execute()
                let first = try #require(sends.value.first?.first)
                earlier.setValue(first)
                try await log.updateTriggers(of: entry, to: triggers).execute()

                _ = try await Container.deviceSync().run().execute()
                actualEntries = try await log.entries(in: everything).execute()
                actualUnsynced = try await log.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actualEntries == expectedEntries)
        #expect(sends.value.count == expectedSends)
        #expect(sends.value.last?.first?.payload != sends.value.first?.first?.payload)
        #expect(actualUnsynced == expectedUnsynced)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The person deleted the app's iCloud data: nothing sent before is there, so all of it goes
    // again.
    @Test func aDeletedZoneSendsEveryRecordAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let zoneDeleted = LockIsolated(false)
        let sent = LockIsolated<[CloudRecord]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: zoneDeleted.value, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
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
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = [2, 2, 4]
        var actual: [Int] = []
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
                try await Container.pressureHistoryStore().append([reading]).execute()
                try await Container.migraineLogStore().append(entry).execute()
                _ = try await sut.run().execute()
                actual.append(sent.value.count)
                _ = try await sut.run().execute()
                actual.append(sent.value.count)

                zoneDeleted.setValue(true)
                _ = try await sut.run().execute()
                actual.append(sent.value.count)
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A pass cut short after its fetch leaves what it fetched in the inbox, here iCloud's copies
    // of the device's own reading and entry. The zone then goes: those copies were the old zone's,
    // so taking them in marks nothing as held by the zone made again, and both go to it.
    @Test func aDeletedZoneSendsAgainTheRecordsHeldHereThatWaitedInTheInbox() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let zoneDeleted = LockIsolated(false)
        let sends = LockIsolated<[[CloudRecord]]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: zoneDeleted.value, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    sends.withValue { $0.append(records) }
                    return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil)
                }.eraseToAnyUnitOfWork()
            }
        let written = LockIsolated<Data?>(nil)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        var expected: Set<String> = []
        var actual: Set<String> = []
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
                Container.syncStateStore.register { state }
                Container.deviceSync.useProduction()
                let sut = Container.deviceSync()
                try await Container.pressureHistoryStore().append([reading]).execute()
                try await Container.migraineLogStore().append(entry).execute()
                _ = try await sut.run().execute()
                let first = try #require(sends.value.first)
                expected = Set(first.map(\.name))
                var cutShort = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value))
                cutShort.inbox = first
                let cutShortState = try PropertyListEncoder().encode(cutShort)
                written.setValue(cutShortState)
                zoneDeleted.setValue(true)

                _ = try await sut.run().execute()
                actual = Set(sends.value.dropFirst().flatMap { $0 }.map(\.name))
            }
        }

        #expect(actual == expected)
        #expect(expected.count == 2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

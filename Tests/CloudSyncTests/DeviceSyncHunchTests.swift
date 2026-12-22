import Afluent
import BarometerService
import CloudKit
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Hunches
import MigraineLog
import Mockable
import PressureHistory
import Testing

// The person's hunches synced as their pain log is: the real sync over each device's real stores on
// disk and its sync state, all in a directory of its own under the temporary directory, removed in a
// `defer` however the test ends, then checked gone. Each device is a test container of its own, and
// every device holds the same data key through a mocked data key store. A mocked iCloud zone answers
// as each test says; where two devices share it, the test keeps it in a LockIsolated as a log of
// every record saved, in order: a fetch gives each record saved since the position its state names
// (the latest of each name), and a send adds to the log. The crypto is real.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncHunchTests {
    @Test func aHunchWrittenChangedAndRemovedOnOneDeviceIsSoOnTheOther() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let log = LockIsolated<[CloudRecord]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { state in
                DeferredTask<FetchedChanges> {
                    let start = state.flatMap { String(bytes: $0, encoding: .utf8) }.flatMap { Int($0) } ?? 0
                    let saved = log.value
                    let latest = Dictionary(saved[start...].map { ($0.name, $0) }) { _, last in last }
                    return FetchedChanges(
                        records: latest.keys.sorted().compactMap { latest[$0] },
                        zoneDeleted: false,
                        state: Data(String(saved.count).utf8)
                    )
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    log.withValue { $0 += records }
                    return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let dataKeys = MockDataKeyStore()
        let dataKey = DataKey()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        func onDevice<Value>(_ name: String, _ body: (DeviceSync, HunchStore) async throws -> Value) async throws -> Value {
            let device = directory.appending(path: name)
            return try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.hunchFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(device.appending(path: "PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(device.appending(path: "MigraineLog.store")) }
                Container.hunchStore.register { Container.hunchFileStore(device.appending(path: "Hunches.store")) }
                Container.dataKeyStore.register { dataKeys }
                Container.recordSync.register { sync }
                Container.syncStateFile.useProduction()
                Container.syncStateStore.register { Container.syncStateFile(device.appending(path: "Sync.state")) }
                Container.deviceSync.useProduction()
                return try await body(Container.deviceSync(), Container.hunchStore())
            }
        }
        let hunch = try Hunch(kinds: .only(PainKind.migraine.category), conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4),
            HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 11.1)
        ])
        let changed = try Hunch(id: hunch.id, kinds: .all, conditions: [
            HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)
        ])
        let removed = try Hunch(conditions: [HunchCondition(series: .usAirQualityIndex, measure: .level, direction: .atOrAbove, threshold: 101)])
        let expectedAfterWriting = [hunch, removed]
        let expectedAfterChanging = [changed]
        var actualAfterWriting: [Hunch] = []
        var actualAfterChanging: [Hunch] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await onDevice("Phone") { sut, hunches in
                try await hunches.keep(hunch).execute()
                try await hunches.keep(removed).execute()
                _ = try await sut.run().execute()
            }
            try await onDevice("Pad") { sut, hunches in
                _ = try await sut.run().execute()
                actualAfterWriting = try await hunches.hunches().execute()
            }
            try await onDevice("Phone") { sut, hunches in
                try await hunches.keep(changed).execute()
                try await hunches.remove(removed.id).execute()
                _ = try await sut.run().execute()
            }

            try await onDevice("Pad") { sut, hunches in
                _ = try await sut.run().execute()
                actualAfterChanging = try await hunches.hunches().execute()
            }
        }

        #expect(Set(actualAfterWriting) == Set(expectedAfterWriting))
        #expect(actualAfterChanging == expectedAfterChanging)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Both devices change the hunch before either syncs; the pad's change is the later, so both keep
    // it.
    @Test func concurrentChangesOfAHunchResolveToTheLaterOnBothDevices() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let log = LockIsolated<[CloudRecord]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { state in
                DeferredTask<FetchedChanges> {
                    let start = state.flatMap { String(bytes: $0, encoding: .utf8) }.flatMap { Int($0) } ?? 0
                    let saved = log.value
                    let latest = Dictionary(saved[start...].map { ($0.name, $0) }) { _, last in last }
                    return FetchedChanges(
                        records: latest.keys.sorted().compactMap { latest[$0] },
                        zoneDeleted: false,
                        state: Data(String(saved.count).utf8)
                    )
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    log.withValue { $0 += records }
                    return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let dataKeys = MockDataKeyStore()
        let dataKey = DataKey()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        func onDevice<Value>(_ name: String, _ body: (DeviceSync, HunchStore) async throws -> Value) async throws -> Value {
            let device = directory.appending(path: name)
            return try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.hunchFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(device.appending(path: "PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(device.appending(path: "MigraineLog.store")) }
                Container.hunchStore.register { Container.hunchFileStore(device.appending(path: "Hunches.store")) }
                Container.dataKeyStore.register { dataKeys }
                Container.recordSync.register { sync }
                Container.syncStateFile.useProduction()
                Container.syncStateStore.register { Container.syncStateFile(device.appending(path: "Sync.state")) }
                Container.deviceSync.useProduction()
                return try await body(Container.deviceSync(), Container.hunchStore())
            }
        }
        let hunch = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002)])
        let phoneChange = try Hunch(id: hunch.id, conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
        ])
        let padChange = try Hunch(id: hunch.id, conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 998)
        ])
        let expected = [padChange]
        var actualPhone: [Hunch] = []
        var actualPad: [Hunch] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await onDevice("Phone") { sut, hunches in
                try await hunches.keep(hunch).execute()
                _ = try await sut.run().execute()
            }
            try await onDevice("Pad") { sut, _ in _ = try await sut.run().execute() }
            try await onDevice("Phone") { _, hunches in try await hunches.keep(phoneChange).execute() }
            try await onDevice("Pad") { _, hunches in try await hunches.keep(padChange).execute() }

            try await onDevice("Pad") { sut, _ in _ = try await sut.run().execute() }
            try await onDevice("Phone") { sut, _ in _ = try await sut.run().execute() }
            try await onDevice("Pad") { sut, _ in _ = try await sut.run().execute() }

            actualPhone = try await onDevice("Phone") { _, hunches in try await hunches.hunches().execute() }
            actualPad = try await onDevice("Pad") { _, hunches in try await hunches.hunches().execute() }
        }

        #expect(actualPhone == expected)
        #expect(actualPad == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // iCloud holds a later version, the other device's: the send conflicts, and this device takes it.
    @Test func aHunchICloudHoldsALaterVersionOfTakesThatVersion() async throws {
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
        let hunch = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002)])
        let mine = try Hunch(id: hunch.id, conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
        ])
        let later = try Hunch(id: hunch.id, conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 995)
        ])
        let expectedHunches = [later]
        let expectedUnsynced: [HunchRecord] = []
        var actualHunches: [Hunch] = []
        var actualUnsynced: [HunchRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let otherDevice = directory.appending(path: "Other/Hunches.store")
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.hunchFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(directory.appending(path: "PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(directory.appending(path: "MigraineLog.store")) }
                Container.hunchStore.register { Container.hunchFileStore(directory.appending(path: "Hunches.store")) }
                Container.dataKeyStore.register { dataKeys }
                Container.recordSync.register { sync }
                Container.syncStateStore.useProduction()
                Container.deviceSync.useProduction()
                let hunches = Container.hunchStore()
                try await hunches.keep(hunch).execute()
                _ = try await Container.deviceSync().run().execute()
                try await hunches.keep(mine).execute()
                // The other device's change, made after this one's: its record, as iCloud holds it.
                let other = Container.hunchFileStore(otherDevice)
                try await other.receive(try await hunches.unsyncedRecords(limit: 10).execute()).execute()
                try await other.keep(later).execute()
                let changed = try #require(try await other.unsyncedRecords(limit: 10).execute().first)
                let payload = try SyncEnvelope.seal(changed.sealed, kind: .hunch, hour: 0, name: changed.name, with: dataKey)
                iCloudVersion.setValue(CloudRecord(
                    name: changed.name, layout: SyncEnvelope.layout, keyIdentifier: changed.keyIdentifier, payload: payload
                ))

                _ = try await Container.deviceSync().run().execute()
                actualHunches = try await hunches.hunches().execute()
                actualUnsynced = try await hunches.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actualHunches == expectedHunches)
        #expect(actualUnsynced == expectedUnsynced)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // iCloud holds an earlier version: this device keeps its own and sends it again in that version's
    // place, with the system fields iCloud told of it.
    @Test func aHunchICloudHoldsAnEarlierVersionOfIsSentAgainInItsPlace() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let earlier = LockIsolated<CloudRecord?>(nil)
        let sends = LockIsolated<[[CloudRecord]]>([])
        let fieldsSent = LockIsolated<[[String: Data]]>([])
        let fields = Data([1, 2, 3])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, systemFields, _ in
                DeferredTask<SentChanges> {
                    sends.withValue { $0.append(records) }
                    fieldsSent.withValue { $0.append(systemFields) }
                    guard let held = earlier.value else {
                        return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil)
                    }
                    earlier.setValue(nil)
                    return SentChanges(
                        saved: [],
                        conflicts: [held],
                        failures: [],
                        state: nil,
                        systemFields: [held.name: fields]
                    )
                }.eraseToAnyUnitOfWork()
            }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let hunch = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002)])
        let changed = try Hunch(id: hunch.id, conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_000)
        ])
        let expectedHunches = [changed]
        let expectedSends = 3
        let expectedUnsynced: [HunchRecord] = []
        var actualHunches: [Hunch] = []
        var actualUnsynced: [HunchRecord] = []
        var name = ""
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.hunchFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(directory.appending(path: "PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(directory.appending(path: "MigraineLog.store")) }
                Container.hunchStore.register { Container.hunchFileStore(directory.appending(path: "Hunches.store")) }
                Container.dataKeyStore.register { dataKeys }
                Container.recordSync.register { sync }
                Container.syncStateStore.useProduction()
                Container.deviceSync.useProduction()
                let hunches = Container.hunchStore()
                try await hunches.keep(hunch).execute()
                _ = try await Container.deviceSync().run().execute()
                let first = try #require(sends.value.first?.first)
                name = first.name
                earlier.setValue(first)
                try await hunches.keep(changed).execute()

                _ = try await Container.deviceSync().run().execute()
                actualHunches = try await hunches.hunches().execute()
                actualUnsynced = try await hunches.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actualHunches == expectedHunches)
        #expect(sends.value.count == expectedSends)
        #expect(sends.value.last?.first?.payload != sends.value.first?.first?.payload)
        #expect(fieldsSent.value.last == [name: fields])
        #expect(actualUnsynced == expectedUnsynced)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The person deleted the app's iCloud data, then signed in to another account: each time, every
    // hunch goes again, its tombstone too.
    @Test func aDeletedZoneAndAnotherAccountEachSendEveryHunchAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let zoneDeleted = LockIsolated(false)
        let account = LockIsolated("person")
        let sent = LockIsolated<[CloudRecord]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: account.value) }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    let deleted = zoneDeleted.value
                    zoneDeleted.setValue(false)
                    return FetchedChanges(records: [], zoneDeleted: deleted, state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    sent.withValue { $0 += records }
                    return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let kept = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002)])
        let removed = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expected = [2, 2, 4, 6]
        var actual: [Int] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.hunchFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(directory.appending(path: "PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(directory.appending(path: "MigraineLog.store")) }
                Container.hunchStore.register { Container.hunchFileStore(directory.appending(path: "Hunches.store")) }
                Container.dataKeyStore.register { dataKeys }
                Container.recordSync.register { sync }
                Container.syncStateStore.useProduction()
                Container.deviceSync.useProduction()
                let sut = Container.deviceSync()
                let hunches = Container.hunchStore()
                try await hunches.keep(kept).execute()
                try await hunches.keep(removed).execute()
                try await hunches.remove(removed.id).execute()
                _ = try await sut.run().execute()
                actual.append(sent.value.count)
                _ = try await sut.run().execute()
                actual.append(sent.value.count)

                zoneDeleted.setValue(true)
                _ = try await sut.run().execute()
                actual.append(sent.value.count)

                account.setValue("someone else")
                _ = try await sut.setEnabled(false).execute()
                _ = try await sut.setEnabled(true).execute()
                actual.append(sent.value.count)
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // An earlier version knows no hunch: the record waits in its inbox, as one of any kind it doesn't
    // know does. This version waits the same way for a hunch in a layout a later version writes.
    @Test func aHunchInALaterLayoutWaitsInTheInboxAndKeepsNothing() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let dataKey = DataKey()
        let laterLayout = CloudRecord(
            name: "hunch",
            layout: SyncEnvelope.layout,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(
                SyncEnvelope.Opened(kind: RecordKind.hunch.rawValue, layout: HunchRecord.layout + 1, hour: 0, sealed: Data([1, 2, 3])),
                name: "hunch",
                with: dataKey
            )
        )
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    FetchedChanges(records: [laterLayout], zoneDeleted: false, state: Data("1".utf8))
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> { SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil) }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let state = directory.appending(path: "Sync.state")
        let expectedStatus = SyncStatus.syncing
        let expectedInbox = [laterLayout]
        let expectedHunches: [Hunch] = []
        var actualStatus: SyncStatus?
        var actualInbox: [CloudRecord] = []
        var actualHunches: [Hunch]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.hunchFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(directory.appending(path: "PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(directory.appending(path: "MigraineLog.store")) }
                Container.hunchStore.register { Container.hunchFileStore(directory.appending(path: "Hunches.store")) }
                Container.dataKeyStore.register { dataKeys }
                Container.recordSync.register { sync }
                Container.syncStateFile.useProduction()
                Container.syncStateStore.register { Container.syncStateFile(state) }
                Container.deviceSync.useProduction()

                actualStatus = try await Container.deviceSync().run().execute()
                actualHunches = try await Container.hunchStore().hunches().execute()
            }
            actualInbox = try PropertyListDecoder().decode(SyncState.self, from: Data(contentsOf: state)).inbox
        }

        #expect(actualStatus == expectedStatus)
        #expect(actualInbox == expectedInbox)
        #expect(actualHunches == expectedHunches)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A hunch, an entry and a reading sent together: no threshold, identifier or name in the clear,
    // and every payload one length, so iCloud can't tell a hunch from the rest.
    @Test func whatIsSentHoldsNoReadableHunchAndLooksLikeEveryOtherRecord() async throws {
        let sent = LockIsolated<[CloudRecord]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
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
        let identifier = UUID()
        let hunch = try Hunch(id: identifier, kinds: .only(PainKind.other(name: PainName("Jaw ache")).category), conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4),
            HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 11.1)
        ])
        let reading = PressureReading(
            pressure: Measurement(value: 1_013.25, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_430),
            source: .weather
        )
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1_797_206_430))
        let needles: [Data] = [1_002.4, 11.1].flatMap { value in
            [
                withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) },
                withUnsafeBytes(of: value.bitPattern.littleEndian) { Data($0) },
                Data(String(value).utf8)
            ]
        } + [
            withUnsafeBytes(of: identifier.uuid) { Data($0) },
            Data(identifier.uuidString.utf8),
            Data("Jaw ache".utf8),
            Data(RecordKind.hunch.rawValue.utf8)
        ]
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let expectedCount = 3
        let expectedPayloadLengths = 1
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.hunchFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(directory.appending(path: "PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(directory.appending(path: "MigraineLog.store")) }
                Container.hunchStore.register { Container.hunchFileStore(directory.appending(path: "Hunches.store")) }
                Container.dataKeyStore.register { dataKeys }
                Container.recordSync.register { sync }
                Container.syncStateStore.useProduction()
                Container.deviceSync.useProduction()
                try await Container.pressureHistoryStore().append([reading]).execute()
                try await Container.migraineLogStore().append(entry).execute()
                try await Container.hunchStore().keep(hunch).execute()

                _ = try await Container.deviceSync().run().execute()
            }
        }
        let records = sent.value
        let bytes = records.map { Data($0.name.utf8) + $0.keyIdentifier + $0.payload }

        #expect(records.count == expectedCount)
        #expect(Set(records.map(\.payload.count)).count == expectedPayloadLengths)
        #expect(bytes.allSatisfy { recordBytes in needles.allSatisfy { recordBytes.range(of: $0) == nil } })
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A hunch fetched from iCloud: its system fields are kept for a later change to go in its place,
    // as an entry's are, where a reading's never are.
    @Test func theSystemFieldsOfAHunchFetchedAreKept() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let fetched = LockIsolated<FetchedChanges?>(nil)
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    fetched.value ?? FetchedChanges(records: [], zoneDeleted: false, state: nil)
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> { SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil) }.eraseToAnyUnitOfWork()
            }
        let hunch = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002)])
        let tag = Data("tag 1".utf8)
        let state = directory.appending(path: "Pad/Sync.state")
        var expected: [String: Data] = [:]
        var actual: [String: Data] = [:]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.hunchFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(directory.appending(path: "Pad/PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(directory.appending(path: "Pad/MigraineLog.store")) }
                Container.hunchStore.register { Container.hunchFileStore(directory.appending(path: "Pad/Hunches.store")) }
                Container.dataKeyStore.register { dataKeys }
                Container.recordSync.register { sync }
                Container.syncStateFile.useProduction()
                Container.syncStateStore.register { Container.syncStateFile(state) }
                Container.deviceSync.useProduction()
                // The phone's hunch, as iCloud holds it.
                let phone = Container.hunchFileStore(directory.appending(path: "Phone/Hunches.store"))
                try await phone.keep(hunch).execute()
                let record = try #require(try await phone.unsyncedRecords(limit: 10).execute().first)
                let payload = try SyncEnvelope.seal(record.sealed, kind: .hunch, hour: 0, name: record.name, with: dataKey)
                fetched.setValue(FetchedChanges(
                    records: [CloudRecord(name: record.name, layout: SyncEnvelope.layout, keyIdentifier: record.keyIdentifier, payload: payload)],
                    zoneDeleted: false,
                    state: Data("1".utf8),
                    systemFields: [record.name: tag, "reading": tag]
                ))
                expected = [record.name: tag]

                _ = try await Container.deviceSync().run().execute()
            }
            actual = try PropertyListDecoder().decode(SyncState.self, from: Data(contentsOf: state)).systemFields
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The account taken the first time marks every hunch to go to it, through the store's own call.
    @Test func takingAnAccountMarksEveryHunchUnsynced() async throws {
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> { FetchedChanges(records: [], zoneDeleted: false, state: nil) }.eraseToAnyUnitOfWork()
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
        let hunches = MockHunchStore()
        given(hunches)
            .markAllUnsynced().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[HunchRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expected = SyncStatus.syncing

        let actual = try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.register { hunches }
            Container.syncStateStore.useProduction()
            Container.deviceSync.useProduction()
            let sut = Container.deviceSync()

            return try await sut.run().execute()
        }

        #expect(actual == expected)
        verify(hunches).markAllUnsynced().called(.once)
        verify(hunches).unsyncedRecords(limit: .any).called(.once)
    }
}

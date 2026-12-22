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

// The system fields of the pain log's entries, which the sync keeps between launches so the first
// change of a synced entry after a relaunch goes in place of iCloud's version: the real sync, over
// the devices' real stores and sync state on disk in a directory of its own under the temporary
// directory (removed in a `defer` however the test ends, then checked gone), or over a mocked state
// store and mocked stores; a mocked data key store and a mocked iCloud zone. Each launch is a test
// container of its own over the same files, so nothing but the files carries over.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncSystemFieldsTests {
    // The zone keeps each record's change tag, as CloudKit does: a save that doesn't name the
    // version iCloud holds comes back as a conflict (serverRecordChanged), with that version.
    @Test(arguments: [false, true])
    func aChangeOfASyncedEntryAfterARelaunchIsAcceptedOnItsFirstSend(deletes: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        struct Zone {
            var log: [CloudRecord] = []
            var tags: [String: Int] = [:]
            var saves = 0
            var conflicts = 0
        }
        let zone = LockIsolated(Zone())
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { state in
                DeferredTask<FetchedChanges> {
                    let start = state.flatMap { String(bytes: $0, encoding: .utf8) }.flatMap { Int($0) } ?? 0
                    let held = zone.value
                    let latest = Dictionary(held.log[start...].map { ($0.name, $0) }) { _, last in last }
                    var fields: [String: Data] = [:]
                    for name in latest.keys {
                        fields[name] = Data("tag \(held.tags[name] ?? 0)".utf8)
                    }
                    return FetchedChanges(
                        records: latest.keys.sorted().compactMap { latest[$0] },
                        zoneDeleted: false,
                        state: Data(String(held.log.count).utf8),
                        systemFields: fields
                    )
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, systemFields, _ in
                DeferredTask<SentChanges> {
                    zone.withValue { zone in
                        var saved: [String] = []
                        var conflicts: [CloudRecord] = []
                        var fields: [String: Data] = [:]
                        for record in records {
                            if let tag = zone.tags[record.name], systemFields[record.name] != Data("tag \(tag)".utf8) {
                                zone.conflicts += 1
                                conflicts += zone.log.filter { $0.name == record.name }.suffix(1)
                                fields[record.name] = Data("tag \(tag)".utf8)
                            } else {
                                let tag = (zone.tags[record.name] ?? 0) + 1
                                zone.tags[record.name] = tag
                                zone.log.append(record)
                                zone.saves += 1
                                saved.append(record.name)
                                fields[record.name] = Data("tag \(tag)".utf8)
                            }
                        }
                        return SentChanges(
                            saved: saved,
                            conflicts: conflicts,
                            failures: [],
                            state: Data(String(zone.log.count).utf8),
                            systemFields: fields
                        )
                    }
                }.eraseToAnyUnitOfWork()
            }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        func launch<Value>(_ body: (DeviceSync, MigraineLogStore) async throws -> Value) async throws -> Value {
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(directory.appending(path: "PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(directory.appending(path: "MigraineLog.store")) }
                Container.hunchStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                Container.recordSync.register { sync }
                Container.syncStateFile.useProduction()
                Container.syncStateStore.register { Container.syncStateFile(directory.appending(path: "Sync.state")) }
                Container.deviceSync.useProduction()
                return try await body(Container.deviceSync(), Container.migraineLogStore())
            }
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expectedSaves = 2
        let expectedConflicts = 0
        let expectedUnsynced: [MigraineLogRecord] = []
        var actualUnsynced: [MigraineLogRecord]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            _ = try await launch { sut, log in
                try await log.append(entry).execute()
                return try await sut.run().execute()
            }

            actualUnsynced = try await launch { sut, log in
                if deletes {
                    try await log.remove(entry).execute()
                } else {
                    try await log.updateTriggers(of: entry, to: Triggers([.stress])).execute()
                }
                _ = try await sut.run().execute()
                return try await log.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(zone.value.saves == expectedSaves)
        #expect(zone.value.conflicts == expectedConflicts)
        #expect(actualUnsynced == expectedUnsynced)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The pad's change is made after the phone's, each device relaunched between its passes, and
    // the phone syncs first: the phone's goes in on its first send; the pad, which hasn't fetched
    // it yet, meets it as a conflict, keeps its own as the later and sends it in its place; the
    // phone takes it in on its next pass.
    @Test func concurrentEditsAcrossRelaunchesResolveToTheLaterOnBothDevices() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        struct Zone {
            var log: [CloudRecord] = []
            var tags: [String: Int] = [:]
            var conflicts = 0
            // How many of the saves a fetch sees, or nil for all: a change feed may lag a save.
            var visible: Int?
        }
        let zone = LockIsolated(Zone())
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { state in
                DeferredTask<FetchedChanges> {
                    let start = state.flatMap { String(bytes: $0, encoding: .utf8) }.flatMap { Int($0) } ?? 0
                    let held = zone.value
                    let end = held.visible ?? held.log.count
                    let latest = Dictionary(held.log[min(start, end) ..< end].map { ($0.name, $0) }) { _, last in last }
                    var fields: [String: Data] = [:]
                    for name in latest.keys {
                        fields[name] = Data("tag \(held.tags[name] ?? 0)".utf8)
                    }
                    return FetchedChanges(
                        records: latest.keys.sorted().compactMap { latest[$0] },
                        zoneDeleted: false,
                        state: Data(String(end).utf8),
                        systemFields: fields
                    )
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, systemFields, _ in
                DeferredTask<SentChanges> {
                    zone.withValue { zone in
                        var saved: [String] = []
                        var conflicts: [CloudRecord] = []
                        var fields: [String: Data] = [:]
                        for record in records {
                            if let tag = zone.tags[record.name], systemFields[record.name] != Data("tag \(tag)".utf8) {
                                zone.conflicts += 1
                                conflicts += zone.log.filter { $0.name == record.name }.suffix(1)
                                fields[record.name] = Data("tag \(tag)".utf8)
                            } else {
                                let tag = (zone.tags[record.name] ?? 0) + 1
                                zone.tags[record.name] = tag
                                zone.log.append(record)
                                saved.append(record.name)
                                fields[record.name] = Data("tag \(tag)".utf8)
                            }
                        }
                        return SentChanges(saved: saved, conflicts: conflicts, failures: [], state: nil, systemFields: fields)
                    }
                }.eraseToAnyUnitOfWork()
            }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        func onDevice<Value>(_ name: String, _ body: (DeviceSync, MigraineLogStore) async throws -> Value) async throws -> Value {
            let device = directory.appending(path: name)
            return try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(device.appending(path: "PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(device.appending(path: "MigraineLog.store")) }
                Container.hunchStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                Container.recordSync.register { sync }
                Container.syncStateFile.useProduction()
                Container.syncStateStore.register { Container.syncStateFile(device.appending(path: "Sync.state")) }
                Container.deviceSync.useProduction()
                return try await body(Container.deviceSync(), Container.migraineLogStore())
            }
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let later = Triggers([.brightLight])
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [entry.replacingTriggers(with: later)]
        let expectedConflicts = [0, 1]
        var actualConflicts: [Int] = []
        var actualPhone: [MigraineEntry] = []
        var actualPad: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            _ = try await onDevice("Phone") { sut, migraineLog in
                try await migraineLog.append(entry).execute()
                return try await sut.run().execute()
            }
            _ = try await onDevice("Pad") { sut, _ in try await sut.run().execute() }
            try await onDevice("Phone") { _, migraineLog in
                try await migraineLog.updateTriggers(of: entry, to: Triggers([.stress])).execute()
            }
            try await onDevice("Pad") { _, migraineLog in
                try await migraineLog.updateTriggers(of: entry, to: later).execute()
            }

            // The pad's fetch doesn't see the phone's change yet, so the pad's send meets it.
            zone.withValue { $0.visible = $0.log.count }
            _ = try await onDevice("Phone") { sut, _ in try await sut.run().execute() }
            actualConflicts.append(zone.value.conflicts)
            actualPad = try await onDevice("Pad") { sut, migraineLog in
                _ = try await sut.run().execute()
                return try await migraineLog.entries(in: everything).execute()
            }
            actualConflicts.append(zone.value.conflicts)
            zone.withValue { $0.visible = nil }
            actualPhone = try await onDevice("Phone") { sut, migraineLog in
                _ = try await sut.run().execute()
                return try await migraineLog.entries(in: everything).execute()
            }
        }

        #expect(actualConflicts == expectedConflicts)
        #expect(actualPhone == expected)
        #expect(actualPad == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Kept system fields name versions in one zone of one account: a deleted zone, a record iCloud
    // no longer holds, and an account taken (Settings' switch off and on), or changed under a pass,
    // leave none to name.
    @Test(arguments: ["zone deleted", "record deleted", "account taken", "account changed"])
    func keptSystemFieldsAreForgottenOnceWhatTheyNameIsGone(reason: String) async throws {
        var before = SyncState()
        before.account = reason == "account taken" ? nil : "person"
        before.engineState = Data("old".utf8)
        before.systemFields = ["entry": Data("tag 1".utf8)]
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
                DeferredTask<FetchedChanges> {
                    let first = fetches.withValue { fetches in
                        fetches += 1
                        return fetches == 1
                    }
                    if first, reason == "account changed" { throw RecordSyncError.accountChanged }
                    return FetchedChanges(
                        records: [],
                        zoneDeleted: reason == "zone deleted",
                        state: nil,
                        deletions: reason == "record deleted" ? ["entry"] : []
                    )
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
        let expected: [String: Data] = [:]

        try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            _ = try await Container.deviceSync().run().execute()
        }
        let actual = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value)).systemFields

        #expect(actual == expected)
    }

    // An entry's record kept here, fetched from iCloud by a fetch or by the engine on its own during
    // a send: its system fields are kept, and what isn't an entry's isn't, as a reading never
    // changes once kept.
    @Test(arguments: [false, true])
    func onlyAnEntrysSystemFieldsAreKept(fetchedDuringASend: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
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
        let records = LockIsolated<[CloudRecord]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    let fetched = fetchedDuringASend ? [] : records.value
                    var fields: [String: Data] = [:]
                    for record in fetched {
                        fields[record.name] = Data("fields of \(record.name)".utf8)
                    }
                    return FetchedChanges(records: fetched, zoneDeleted: false, state: Data("1".utf8), systemFields: fields)
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { sent, _, _ in
                DeferredTask<SentChanges> {
                    let fetched = fetchedDuringASend ? records.value : []
                    var fields: [String: Data] = [:]
                    for record in fetched {
                        fields[record.name] = Data("fields of \(record.name)".utf8)
                    }
                    return SentChanges(
                        saved: sent.map(\.name),
                        conflicts: [],
                        failures: [],
                        fetched: fetched,
                        state: Data("2".utf8),
                        systemFields: fields
                    )
                }.eraseToAnyUnitOfWork()
            }
        let ownReading = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 120),
            source: .weather
        )
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        var expected: [String: Data] = [:]
        var actual: [String: Data]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            // The other device's records, as iCloud holds them.
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let history = Container.pressureHistoryFileStore(directory.appending(path: "Other/PressureHistory.store"))
                let log = Container.migraineLogFileStore(directory.appending(path: "Other/MigraineLog.store"))
                try await history.append([reading]).execute()
                try await log.append(entry).execute()
                let readingRecord = try #require(try await history.unsyncedRecords(limit: 10).execute().first)
                let entryRecord = try #require(try await log.unsyncedRecords(limit: 10).execute().first)
                let readingPayload = try SyncEnvelope.seal(
                    readingRecord.sealed,
                    kind: .reading,
                    hour: readingRecord.hour,
                    name: readingRecord.name,
                    with: dataKey
                )
                let entryPayload = try SyncEnvelope.seal(
                    entryRecord.sealed,
                    kind: .entry,
                    hour: entryRecord.hour,
                    name: entryRecord.name,
                    with: dataKey
                )
                records.setValue([
                    CloudRecord(
                        name: readingRecord.name,
                        layout: SyncEnvelope.layout,
                        keyIdentifier: readingRecord.keyIdentifier,
                        payload: readingPayload
                    ),
                    CloudRecord(name: entryRecord.name, layout: SyncEnvelope.layout, keyIdentifier: entryRecord.keyIdentifier, payload: entryPayload)
                ])
                expected = [entryRecord.name: Data("fields of \(entryRecord.name)".utf8)]
            }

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
                // Something of its own to send, so a send runs.
                try await Container.pressureHistoryStore().append([ownReading]).execute()
                _ = try await Container.deviceSync().run().execute()
            }
            actual = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value)).systemFields
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A device that synced before the system fields were kept picks up where it left off: the same
    // account, the engine's state, nothing marked to go again.
    @Test func aStateWrittenBeforeSystemFieldsWereKeptPicksUpWhereItLeftOff() async throws {
        struct EarlierState: Encodable {
            var enabled: Bool
            var account: String?
            var engineState: Data?
            var inbox: [CloudRecord]
        }
        let engineState = Data("old".utf8)
        let encoded = try PropertyListEncoder().encode(EarlierState(enabled: true, account: "person", engineState: engineState, inbox: []))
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
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            return try await Container.deviceSync().run().execute()
        }

        #expect(actual == expected)
        verify(sync).fetchChanges(from: .value(engineState)).called(.once)
        verify(history).markAllUnsynced().called(.never)
        verify(log).markAllUnsynced().called(.never)
    }

    // The engine, sending on its own, may save an entry this pass didn't send: its new system
    // fields replace those kept.
    @Test func systemFieldsLearnedOfAnEntryKeptAlreadyReplaceTheKeptOnes() async throws {
        var before = SyncState()
        before.account = "person"
        before.systemFields = ["entry": Data("tag 1".utf8)]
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
                        records: [],
                        zoneDeleted: false,
                        state: nil,
                        systemFields: ["entry": Data("tag 2".utf8), "reading": Data("tag 1".utf8)]
                    )
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKeys().willReturn([DataKey()])
        let history = MockPressureHistoryStore()
        given(history).unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log).unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[MigraineLogRecord]> { [] }.eraseToAnyUnitOfWork() }
        let expected = ["entry": Data("tag 2".utf8)]

        try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            _ = try await Container.deviceSync().run().execute()
        }
        let actual = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value)).systemFields

        #expect(actual == expected)
    }

    // An entry's record iCloud said it doesn't hold when sent, and that wasn't saved again: its
    // kept system fields name nothing.
    @Test func anEntryICloudDoesNotHoldWhenSentHasItsSystemFieldsForgotten() async throws {
        let dataKey = DataKey()
        var before = SyncState()
        before.account = "person"
        before.systemFields = ["entry": Data("tag 1".utf8), "other": Data("tag 3".utf8)]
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
            .send(.any, systemFields: .any, from: .any).willProduce { _, _, _ in
                DeferredTask<SentChanges> {
                    SentChanges(saved: [], conflicts: [], failures: [], state: nil, deletions: ["entry"])
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let unsent = LockIsolated([MigraineLogRecord(name: "entry", hour: 0, keyIdentifier: dataKey.identifier, sealed: Data([1, 2, 3]))])
        let history = MockPressureHistoryStore()
        given(history)
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let log = MockMigraineLogStore()
        given(log)
            .unsyncedRecords(limit: .any).willProduce { _ in
                DeferredTask<[MigraineLogRecord]> {
                    unsent.withValue { unsent in
                        defer { unsent = [] }
                        return unsent
                    }
                }.eraseToAnyUnitOfWork()
            }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let expected = ["other": Data("tag 3".utf8)]

        try await withTestContainer {
            Container.recordSync.register { sync }
            Container.dataKeyStore.register { dataKeys }
            Container.pressureHistoryStore.register { history }
            Container.migraineLogStore.register { log }
            Container.hunchStore.useProduction()
            Container.syncStateStore.register { state }
            Container.deviceSync.useProduction()
            _ = try await Container.deviceSync().run().execute()
        }
        let actual = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value)).systemFields

        #expect(actual == expected)
    }

    // The engine hands back what iCloud told of each record once, so it goes in the same write as
    // the records that came: a pass that stops at the next store call (a full disk, the app ended)
    // still leaves an entry's system fields for the next launch, whose change of the entry then
    // goes in place of iCloud's version on its first send. What was fetched waits in the inbox
    // beside them, kept before anything is sent.
    @Test(arguments: ["send", "fetch"])
    func systemFieldsLearnedAreKeptThoughThePassStopsAtTheNextStoreCall(learnedBy: String) async throws {
        let dataKey = DataKey()
        var before = SyncState()
        before.account = "person"
        let encoded = try PropertyListEncoder().encode(before)
        let written = LockIsolated<Data?>(encoded)
        let state = MockSyncStateStore()
        given(state)
            .read().willProduce { written.value }
            .write(.any).willProduce { data in written.setValue(data) }
        let tag = Data("tag 1".utf8)
        let arrived = CloudRecord(
            name: "entry",
            layout: SyncEnvelope.layout,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(Data([1, 2, 3]), kind: .entry, hour: 0, name: "entry", with: dataKey)
        )
        let launches = LockIsolated(0)
        let sentFields = LockIsolated<[[String: Data]]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    guard learnedBy == "fetch", launches.value == 1 else {
                        return FetchedChanges(records: [], zoneDeleted: false, state: nil)
                    }
                    return FetchedChanges(records: [arrived], zoneDeleted: false, state: Data("1".utf8), systemFields: ["entry": tag])
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, systemFields, _ in
                DeferredTask<SentChanges> {
                    sentFields.withValue { $0.append(systemFields) }
                    return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil, systemFields: ["entry": tag])
                }.eraseToAnyUnitOfWork()
            }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let entry = MigraineLogRecord(name: "entry", hour: 0, keyIdentifier: dataKey.identifier, sealed: Data([1, 2, 3]))
        let unsent = LockIsolated<[MigraineLogRecord]>([])
        let history = MockPressureHistoryStore()
        given(history)
            .unsyncedRecords(limit: .any).willProduce { _ in DeferredTask<[PressureHistoryRecord]> { [] }.eraseToAnyUnitOfWork() }
            .markSynced(.any).willProduce { _ in DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        // The first launch's store fails at the call after the fields came: the log's receive of
        // what was fetched, or its marking of what was sent.
        let log = MockMigraineLogStore()
        given(log)
            .unsyncedRecords(limit: .any).willProduce { _ in
                DeferredTask<[MigraineLogRecord]> {
                    unsent.withValue { unsent in
                        defer { unsent = [] }
                        return unsent
                    }
                }.eraseToAnyUnitOfWork()
            }
            .receive(.any).willProduce { _ in
                DeferredTask<Void> {
                    guard launches.value == 2 else { throw MigraineLogError.cannotSave }
                }.eraseToAnyUnitOfWork()
            }
            .markSynced(.any).willProduce { _ in
                DeferredTask<Void> {
                    guard launches.value == 2 else { throw MigraineLogError.cannotSave }
                }.eraseToAnyUnitOfWork()
            }
        // Each launch the entry waits to go out once: sent in the first, or changed in the second.
        func launch() async throws -> SyncStatus {
            let launch = launches.withValue { launches in
                launches += 1
                return launches
            }
            unsent.setValue(learnedBy == "send" || launch == 2 ? [entry] : [])
            return try await withTestContainer {
                Container.recordSync.register { sync }
                Container.dataKeyStore.register { dataKeys }
                Container.pressureHistoryStore.register { history }
                Container.migraineLogStore.register { log }
                Container.hunchStore.useProduction()
                Container.syncStateStore.register { state }
                Container.deviceSync.useProduction()
                return try await Container.deviceSync().run().execute()
            }
        }
        let expectedFirst = SyncStatus.notSyncing(.unavailable)
        let expectedFields = ["entry": tag]

        let actualFirst = try await launch()
        let actualKept = try PropertyListDecoder().decode(SyncState.self, from: try #require(written.value)).systemFields
        _ = try await launch()

        #expect(actualFirst == expectedFirst)
        #expect(actualKept == expectedFields)
        #expect(sentFields.value.last == expectedFields)
    }
}

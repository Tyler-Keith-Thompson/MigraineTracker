import Afluent
import BarometerService
import CloudKit
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import PressureHistory
import Testing

// The person's devices syncing, each simulated by a test container of its own: the real sync over
// that device's real stores on disk and its sync state in a file, all in a directory of its own
// under the temporary directory, removed in a `defer` however the test ends, then checked gone.
// Both devices hold the same data key, through a mocked data key store, as two that shared it do.
// Every device reaches one mocked iCloud zone, which the test keeps in a LockIsolated as a log of
// every record saved, in order: a fetch gives each record saved since the position its state names
// (the latest of each name), and a send adds to the log. The crypto is real.
// Each test runs a device's work with a local `onDevice(_:_:)`.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncTwoDeviceTests {
    @Test func aReadingAndAnEntryWrittenOnOneDeviceAppearOnTheOther() async throws {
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
        func onDevice<Value>(
            _ name: String,
            _ body: (DeviceSync, PressureHistoryStore, MigraineLogStore) async throws -> Value
        ) async throws -> Value {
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
                return try await body(Container.deviceSync(), Container.pressureHistoryStore(), Container.migraineLogStore())
            }
        }
        let reading = PressureReading(
            pressure: Measurement(value: 100.8, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_430),
            source: .barometer,
            location: Coordinate(latitude: 40.71, longitude: -74.01)
        )
        let entry = MigraineEntry(
            id: UUID(),
            start: Date(timeIntervalSince1970: 1_797_206_400),
            end: nil,
            severity: nil,
            kind: .jointPain(nil),
            triggers: Triggers([.stress])
        )
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedStatuses: [SyncStatus] = [.syncing, .syncing]
        let expectedReadings = [reading]
        let expectedEntries = [entry]
        var actualStatuses: [SyncStatus] = []
        var actualReadings: [PressureReading] = []
        var actualEntries: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            actualStatuses.append(try await onDevice("Phone") { sut, history, migraineLog in
                try await history.append([reading]).execute()
                try await migraineLog.append(entry).execute()
                return try await sut.run().execute()
            })

            try await onDevice("Pad") { sut, history, migraineLog in
                actualStatuses.append(try await sut.run().execute())
                actualReadings = try await history.readings(in: everything).execute()
                actualEntries = try await migraineLog.entries(in: everything).execute()
            }
        }

        #expect(actualStatuses == expectedStatuses)
        #expect(actualReadings == expectedReadings)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func anEditAndADeleteOfEntriesReachTheOtherDevice() async throws {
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
        let edited = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let deleted = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let triggers = Triggers([.poorSleep, .alcohol])
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [edited.replacingTriggers(with: triggers)]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            _ = try await onDevice("Phone") { sut, migraineLog in
                try await migraineLog.append(edited).execute()
                try await migraineLog.append(deleted).execute()
                return try await sut.run().execute()
            }
            _ = try await onDevice("Pad") { sut, _ in try await sut.run().execute() }
            _ = try await onDevice("Phone") { sut, migraineLog in
                try await migraineLog.updateTriggers(of: edited, to: triggers).execute()
                try await migraineLog.remove(deleted).execute()
                return try await sut.run().execute()
            }

            actual = try await onDevice("Pad") { sut, migraineLog in
                _ = try await sut.run().execute()
                return try await migraineLog.entries(in: everything).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The pad's change is made after the phone's, and the phone syncs first: the pad takes in the
    // phone's earlier change, keeps its own, and sends it; the phone takes it in on its next pass.
    @Test func concurrentEditsResolveToTheLaterOnBothDevices() async throws {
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

            _ = try await onDevice("Phone") { sut, _ in try await sut.run().execute() }
            actualPad = try await onDevice("Pad") { sut, migraineLog in
                _ = try await sut.run().execute()
                return try await migraineLog.entries(in: everything).execute()
            }
            actualPhone = try await onDevice("Phone") { sut, migraineLog in
                _ = try await sut.run().execute()
                return try await migraineLog.entries(in: everything).execute()
            }
        }

        #expect(actualPhone == expected)
        #expect(actualPad == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A record from a later version of the app (a kind this one doesn't know, a later layout of one
    // it does, or a later envelope, which this one doesn't open) is kept in the sync's state as it
    // came, for a version that reads it.
    @Test func aRecordOfAKindOrLayoutALaterVersionWritesIsKeptAndNotRead() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let dataKey = DataKey()
        let unknownKind = CloudRecord(
            name: "sleep",
            layout: 1,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(
                SyncEnvelope.Opened(kind: "sleep", layout: 1, hour: 1, sealed: Data([1, 2, 3])),
                name: "sleep",
                with: dataKey
            )
        )
        let laterLayout = CloudRecord(
            name: "entry",
            layout: 1,
            keyIdentifier: dataKey.identifier,
            payload: try SyncEnvelope.seal(
                SyncEnvelope.Opened(kind: "entry", layout: 99, hour: 1, sealed: Data([4, 5, 6])),
                name: "entry",
                with: dataKey
            )
        )
        let laterEnvelope = CloudRecord(name: "later", layout: 2, keyIdentifier: dataKey.identifier, payload: Data([7, 8, 9]))
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { _ in
                DeferredTask<FetchedChanges> {
                    FetchedChanges(records: [unknownKind, laterLayout, laterEnvelope], zoneDeleted: false, state: Data("1".utf8))
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> { SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: nil) }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let state = directory.appending(path: "Sync.state")
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedStatus = SyncStatus.syncing
        let expectedInbox = [laterLayout, laterEnvelope, unknownKind]
        let expectedEntries: [MigraineEntry] = []
        var actualStatus: SyncStatus?
        var actualInbox: [CloudRecord] = []
        var actualEntries: [MigraineEntry] = [MigraineEntry(start: .distantPast)]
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
                Container.syncStateFile.useProduction()
                Container.syncStateStore.register { Container.syncStateFile(state) }
                Container.deviceSync.useProduction()

                actualStatus = try await Container.deviceSync().run().execute()
                actualEntries = try await Container.migraineLogStore().entries(in: everything).execute()
            }
            actualInbox = try PropertyListDecoder().decode(SyncState.self, from: Data(contentsOf: state)).inbox
        }

        #expect(actualStatus == expectedStatus)
        #expect(actualInbox == expectedInbox)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The pad holds a key of its own until key sharing brings it the phone's: the phone's records
    // wait in its sync's state until then, and its next pass keeps them.
    @Test func aRecordUnderAKeyNotYetHeldIsKeptAndOpenedOnceTheKeyArrives() async throws {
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
        let phoneKey = DataKey()
        let padKey = DataKey()
        let phoneKeys = MockDataKeyStore()
        given(phoneKeys)
            .dataKey().willReturn(phoneKey)
            .dataKeys().willReturn([phoneKey])
            .dataKey(identifiedBy: .value(phoneKey.identifier)).willReturn(phoneKey)
        let shared = LockIsolated(false)
        let padKeys = MockDataKeyStore()
        given(padKeys)
            .dataKey().willReturn(padKey)
            .dataKeys().willProduce { shared.value ? [padKey, phoneKey] : [padKey] }
            .dataKey(identifiedBy: .any).willProduce { identifier throws(DataKeyError) in
                if identifier == padKey.identifier { return padKey }
                guard shared.value, identifier == phoneKey.identifier else { throw .missing }
                return phoneKey
            }
        func onDevice<Value>(
            _ name: String,
            keys: MockDataKeyStore,
            _ body: (DeviceSync, MigraineLogStore) async throws -> Value
        ) async throws -> Value {
            let device = directory.appending(path: name)
            return try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.migraineLogFileStore.useProduction()
                Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(device.appending(path: "PressureHistory.store")) }
                Container.migraineLogStore.register { Container.migraineLogFileStore(device.appending(path: "MigraineLog.store")) }
                Container.hunchStore.useProduction()
                Container.dataKeyStore.register { keys }
                Container.recordSync.register { sync }
                Container.syncStateFile.useProduction()
                Container.syncStateStore.register { Container.syncStateFile(device.appending(path: "Sync.state")) }
                Container.deviceSync.useProduction()
                return try await body(Container.deviceSync(), Container.migraineLogStore())
            }
        }
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedBefore: [MigraineEntry] = []
        let expectedAfter = [entry]
        var actualBefore: [MigraineEntry] = [entry]
        var actualAfter: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            _ = try await onDevice("Phone", keys: phoneKeys) { sut, migraineLog in
                try await migraineLog.append(entry).execute()
                return try await sut.run().execute()
            }
            actualBefore = try await onDevice("Pad", keys: padKeys) { sut, migraineLog in
                _ = try await sut.run().execute()
                return try await migraineLog.entries(in: everything).execute()
            }

            shared.setValue(true)
            actualAfter = try await onDevice("Pad", keys: padKeys) { sut, migraineLog in
                _ = try await sut.run().execute()
                return try await migraineLog.entries(in: everything).execute()
            }
        }

        #expect(actualBefore == expectedBefore)
        #expect(actualAfter == expectedAfter)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Each record sent carries its store's sealed bytes, its kind and its hour sealed again
    // together: no pressure, time, place, identifier or name of the reading or entry is in the
    // bytes, in any of the encodings the stores or Foundation would write it in, nor which kind of
    // record it is. Its clear fields, as CloudKit holds them, are the same for each kind: the same
    // keys, the same layout and a payload of the same length.
    @Test func whatIsSentHoldsNoReadablePressureTimeLocationEntryOrKind() async throws {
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
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let timestamp = Date(timeIntervalSince1970: 1_797_206_430)
        let reading = PressureReading(
            pressure: Measurement(value: 1_013.25, unit: .hectopascals),
            timestamp: timestamp,
            source: .weather,
            location: Coordinate(latitude: 40.7128, longitude: -74.006)
        )
        let identifier = UUID()
        let entry = MigraineEntry(
            id: identifier,
            start: timestamp,
            end: nil,
            severity: nil,
            kind: .other(name: try PainName("Jaw ache")),
            triggers: Triggers([.stress], other: try TriggerName("Thunder"))
        )
        func encodings(_ value: Double) -> [Data] {
            [
                withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) },
                withUnsafeBytes(of: value.bitPattern.littleEndian) { Data($0) },
                withUnsafeBytes(of: Float(value).bitPattern.bigEndian) { Data($0) },
                withUnsafeBytes(of: Float(value).bitPattern.littleEndian) { Data($0) },
                Data(String(value).utf8)
            ]
        }
        let hour = Int64(1_797_206_430 / 3_600)
        let needles: [Data] = encodings(1_013.25) + encodings(101.325) + encodings(101_325)
            + encodings(timestamp.timeIntervalSince1970) + encodings(timestamp.timeIntervalSinceReferenceDate)
            + encodings(40.7128) + encodings(-74.006)
            + [
                withUnsafeBytes(of: hour.bigEndian) { Data($0) },
                withUnsafeBytes(of: hour.littleEndian) { Data($0) },
                withUnsafeBytes(of: identifier.uuid) { Data($0) },
                Data(identifier.uuidString.utf8),
                Data("Jaw ache".utf8),
                Data("Thunder".utf8)
            ]
            + RecordKind.allCases.map { Data($0.rawValue.utf8) }
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let zone = CKRecordZone.ID(zoneName: "Records", ownerName: CKCurrentUserDefaultName)
        let expectedCount = 2
        let expectedFields: Set<[String]> = [["keyIdentifier", "layout", "payload"]]
        let expectedLayouts: Set<Int> = [SyncEnvelope.layout]
        let expectedPayloadLengths = 1
        var actualStatus: SyncStatus?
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
                try await Container.migraineLogStore().append(entry).execute()

                actualStatus = try await Container.deviceSync().run().execute()
            }
        }
        let records = sent.value
        let bytes = records.map { record in
            Data(record.name.utf8)
                + withUnsafeBytes(of: Int64(record.layout).bigEndian) { Data($0) }
                + withUnsafeBytes(of: Int64(record.layout).littleEndian) { Data($0) }
                + record.keyIdentifier
                + record.payload
        }

        #expect(actualStatus == .syncing)
        #expect(records.count == expectedCount)
        #expect(Set(records.map { $0.record(in: zone, systemFields: nil).allKeys().sorted() }) == expectedFields)
        #expect(Set(records.map(\.layout)) == expectedLayouts)
        #expect(Set(records.map(\.payload.count)).count == expectedPayloadLengths)
        for (record, recordBytes) in zip(records, bytes) {
            for needle in needles {
                #expect(recordBytes.firstRange(of: needle) == nil, "\(record.name) holds \(needle as NSData)")
            }
        }
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

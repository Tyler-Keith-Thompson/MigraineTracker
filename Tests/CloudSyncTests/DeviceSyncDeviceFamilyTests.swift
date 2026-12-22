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

// A barometer reading's device family (reading layout 6) syncing: the iPad's readings reach the
// iPhone with their family, and of a minute both recorded, the iPhone's stands on both devices; a
// minute only the iPad recorded keeps the iPad's everywhere. Each device is simulated by a test
// container of its own, as in DeviceSyncTwoDeviceTests.swift: the real sync over that device's real
// stores on disk and its sync state in a file, all in a directory of its own under the temporary
// directory, removed in a `defer` however the test ends, then checked gone. Both devices hold the
// same data key through a mocked data key store, and reach one mocked iCloud zone, a log of every
// record saved, in order. The crypto is real. 1_797_433_200 is 2026-12-16T15:00Z.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncDeviceFamilyTests {
    @Test func theIPadsReadingsReachTheIPhoneWithTheirFamilyAndTheIPhonesOfAMinuteStandsOnBoth() async throws {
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
        let fifteen = Date(timeIntervalSince1970: 1_797_433_200)
        let iPadShared = PressureReading(
            pressure: Measurement(value: 100.2, unit: .kilopascals),
            timestamp: fifteen.addingTimeInterval(5),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: .iPad
        )
        let iPadAlone = PressureReading(
            pressure: Measurement(value: 100.3, unit: .kilopascals),
            timestamp: fifteen.addingTimeInterval(65),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: .iPad
        )
        let iPhone = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: fifteen.addingTimeInterval(30),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: .iPhone
        )
        let everything = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedLayouts: Set = [6]
        let expected = [iPhone, iPadAlone]
        var actualOnIPhone: [PressureReading] = []
        var actualOnIPad: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await onDevice("Pad") { sut, history, _ in
                try await history.append([iPadShared, iPadAlone]).execute()
                _ = try await sut.run().execute()
            }
            try await onDevice("Phone") { sut, history, _ in
                try await history.append([iPhone]).execute()
                _ = try await sut.run().execute()
                actualOnIPhone = try await history.readings(in: everything).execute()
            }
            try await onDevice("Pad") { sut, history, _ in
                _ = try await sut.run().execute()
                actualOnIPad = try await history.readings(in: everything).execute()
            }
        }
        let actualLayouts = Set(try log.value.map { record in try SyncEnvelope.open(record, with: dataKey).layout })

        #expect(actualOnIPhone == expected)
        #expect(actualOnIPad == expected)
        #expect(actualLayouts == expectedLayouts)
        #expect(log.value.count == 3)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

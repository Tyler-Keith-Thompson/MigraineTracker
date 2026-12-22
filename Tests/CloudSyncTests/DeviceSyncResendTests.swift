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

// What goes out again when the person turns the sync off and on: the real sync over the device's
// real stores on disk and its sync state in a file, in a directory of its own under the temporary
// directory, removed in a `defer` however the test ends, then checked gone; a mocked data key store
// and one mocked iCloud zone, which the test keeps in a LockIsolated as a log of every record saved,
// in order: a fetch gives each record saved since the position its state names (the latest of each
// name), and a send adds to the log and names the position after it.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncResendTests {
    // Off and on again takes the account afresh and fetches the whole zone: what it holds of this
    // device's readings and summaries is there already, and only what changed while off goes.
    @Test func offAndOnWithTheSameAccountSendsNoReadingOrSummaryTheZoneHolds() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let zone = LockIsolated<[CloudRecord]>([])
        let sends = LockIsolated<[[CloudRecord]]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { state in
                DeferredTask<FetchedChanges> {
                    let start = state.flatMap { String(bytes: $0, encoding: .utf8) }.flatMap { Int($0) } ?? 0
                    let saved = zone.value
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
                    sends.withValue { $0.append(records) }
                    let count = zone.withValue { zone in
                        zone += records
                        return zone.count
                    }
                    return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: Data(String(count).utf8))
                }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let barometer = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let weather = PressureReading(
            pressure: Measurement(value: 101.5, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 0),
            source: .weather
        )
        let whileOff = PressureReading(
            pressure: Measurement(value: 101.2, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_200),
            source: .weather
        )
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        let expectedCounts = [2, 1]
        let expectedUnsynced: [PressureHistoryRecord] = []
        var actualResent: Set<String> = []
        var actualUnsynced: [PressureHistoryRecord]?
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
                Container.syncStateStore.register { Container.syncStateFile(directory.appending(path: "Sync.state")) }
                Container.deviceSync.useProduction()
                let sut = Container.deviceSync()
                let history = Container.pressureHistoryStore()
                // A summary of the barometer's hour and the weather's reading, which is never summed up.
                try await history.append([barometer, weather]).execute()
                _ = try await history.compact(now: now).execute()
                _ = try await sut.run().execute()
                _ = try await sut.setEnabled(false).execute()
                try await history.append([whileOff]).execute()
                let changedWhileOff = Set(try await history.unsyncedRecords(limit: 10).execute().map(\.name))

                _ = try await sut.setEnabled(true).execute()
                actualResent = Set(sends.value.dropFirst().flatMap { $0 }.map(\.name)).subtracting(changedWhileOff)
                actualUnsynced = try await history.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(sends.value.map(\.count) == expectedCounts)
        #expect(actualResent.isEmpty)
        #expect(actualUnsynced == expectedUnsynced)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // An account that never held the device's records, or a zone emptied meanwhile, gets every one.
    @Test func onWithAZoneHoldingNoneOfTheRecordsSendsEveryOne() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let zone = LockIsolated<[CloudRecord]>([])
        let sends = LockIsolated<[[CloudRecord]]>([])
        let sync = MockRecordSync()
        given(sync)
            .account().willProduce { DeferredTask<SyncAccount> { .available(identifier: "person") }.eraseToAnyUnitOfWork() }
            .fetchChanges(from: .any).willProduce { state in
                DeferredTask<FetchedChanges> {
                    let start = state.flatMap { String(bytes: $0, encoding: .utf8) }.flatMap { Int($0) } ?? 0
                    let saved = zone.value
                    let latest = Dictionary(saved[min(start, saved.count)...].map { ($0.name, $0) }) { _, last in last }
                    return FetchedChanges(
                        records: latest.keys.sorted().compactMap { latest[$0] },
                        zoneDeleted: false,
                        state: Data(String(saved.count).utf8)
                    )
                }.eraseToAnyUnitOfWork()
            }
            .send(.any, systemFields: .any, from: .any).willProduce { records, _, _ in
                DeferredTask<SentChanges> {
                    sends.withValue { $0.append(records) }
                    let count = zone.withValue { zone in
                        zone += records
                        return zone.count
                    }
                    return SentChanges(saved: records.map(\.name), conflicts: [], failures: [], state: Data(String(count).utf8))
                }.eraseToAnyUnitOfWork()
            }
            .stop().willProduce { DeferredTask<Void> {}.eraseToAnyUnitOfWork() }
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(dataKey)
            .dataKeys().willReturn([dataKey])
            .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
        let barometer = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let weather = PressureReading(
            pressure: Measurement(value: 101.5, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 0),
            source: .weather
        )
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        let expectedCounts = [3, 3]
        var actualFirst: Set<String> = []
        var actualSecond: Set<String> = []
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
                Container.syncStateStore.register { Container.syncStateFile(directory.appending(path: "Sync.state")) }
                Container.deviceSync.useProduction()
                let sut = Container.deviceSync()
                let history = Container.pressureHistoryStore()
                try await history.append([barometer, weather]).execute()
                _ = try await history.compact(now: now).execute()
                try await Container.migraineLogStore().append(entry).execute()
                _ = try await sut.run().execute()
                _ = try await sut.setEnabled(false).execute()
                // Another account's zone, or this one's emptied: none of the device's records.
                zone.setValue([])

                _ = try await sut.setEnabled(true).execute()
                actualFirst = Set(sends.value.first?.map(\.name) ?? [])
                actualSecond = Set(sends.value.dropFirst().flatMap { $0 }.map(\.name))
            }
        }

        #expect(sends.value.map(\.count) == expectedCounts)
        #expect(actualSecond == actualFirst)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

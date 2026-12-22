import Afluent
import CloudSync
import ConcurrencyExtras
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import Mockable
import PressureHistory
import PropertyBased
import Sampling
import Testing

// Two devices change one entry and sync in any order; once both have synced twice more, both hold
// what a naive reference says: nothing when either deleted it, else the triggers changed last. Each
// device is the real sync over its real log on disk, its state in a file, in a directory of its own
// under the temporary directory, removed in a `defer` however the test ends; both reach one mocked
// iCloud zone kept as a log of every record saved, as DeviceSyncTwoDeviceTests keeps it.
@Suite(.timeLimit(.minutes(1)))
struct DeviceSyncPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. The changes happen one after another, so each is made later than
    // the one before, as the stores date them.
    @Test("Edits and deletes on two devices, synced in any order, end as the naive rule says", .tags(.randomized))
    func editsAndDeletesOnTwoDevicesEndAsTheNaiveRuleSays() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 15, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: directory) }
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
            let dataKey = DataKey()
            let dataKeys = MockDataKeyStore()
            given(dataKeys)
                .dataKey().willReturn(dataKey)
                .dataKeys().willReturn([dataKey])
                .dataKey(identifiedBy: .value(dataKey.identifier)).willReturn(dataKey)
            func onDevice<Value>(_ device: Int, _ body: (DeviceSync, MigraineLogStore) async throws -> Value) async throws -> Value {
                let folder = directory.appending(path: "Device\(device)")
                return try await withTestContainer {
                    Container.pressureHistoryFileStore.useProduction()
                    Container.migraineLogFileStore.useProduction()
                    Container.pressureHistoryStore.register { Container.pressureHistoryFileStore(folder.appending(path: "PressureHistory.store")) }
                    Container.migraineLogStore.register { Container.migraineLogFileStore(folder.appending(path: "MigraineLog.store")) }
                    Container.hunchStore.useProduction()
                    Container.dataKeyStore.register { dataKeys }
                    Container.recordSync.register { sync }
                    Container.syncStateFile.useProduction()
                    Container.syncStateStore.register { Container.syncStateFile(folder.appending(path: "Sync.state")) }
                    Container.deviceSync.useProduction()
                    return try await body(Container.deviceSync(), Container.migraineLogStore())
                }
            }
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let everything = DateInterval(start: .distantPast, end: .distantFuture)
            // The reference: deleted once either device deletes it, else the last change kept.
            var deleted = false
            var lastTriggers = Triggers()
            do {
                _ = try await onDevice(0) { sut, migraineLog in
                    try await migraineLog.append(entry).execute()
                    return try await sut.run().execute()
                }
                _ = try await onDevice(1) { sut, _ in try await sut.run().execute() }
                for _ in 0 ..< generator.integer(in: 1 ... 8) {
                    let device = generator.integer(in: 0 ... 1)
                    switch generator.integer(in: 0 ... 5) {
                    case 0:
                        // A device that took in the deletion has no entry to remove: one was deleted
                        // either way.
                        try await onDevice(device) { _, migraineLog in _ = try? await migraineLog.remove(entry).execute() }
                        deleted = true
                    case 1, 2, 3:
                        let triggers = Triggers(Set(Trigger.allCases.filter { _ in generator.bernoulli(0.3) }))
                        // A device that took in the deletion has no entry to change.
                        let changed = try await onDevice(device) { _, migraineLog in
                            (try? await migraineLog.updateTriggers(of: entry, to: triggers).execute()) != nil
                        }
                        if changed {
                            lastTriggers = triggers
                        }
                    default:
                        _ = try await onDevice(device) { sut, _ in try await sut.run().execute() }
                    }
                }
                let expected = deleted ? [] : [entry.replacingTriggers(with: lastTriggers)]

                var actual: [[MigraineEntry]] = []
                for device in [0, 1, 0, 1] {
                    _ = try await onDevice(device) { sut, _ in try await sut.run().execute() }
                }
                for device in [0, 1] {
                    actual.append(try await onDevice(device) { _, migraineLog in try await migraineLog.entries(in: everything).execute() })
                }

                #expect(actual == [expected, expected])
            } catch {
                Issue.record(error)
            }
        }
    }
}

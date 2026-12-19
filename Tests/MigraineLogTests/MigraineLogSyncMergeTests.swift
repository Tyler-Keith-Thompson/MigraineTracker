import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// How versions of one entry that arrive are merged, and what the sync calls leave in the store's
// file, read back by the store opened again. Each device is a file store in a directory of its own
// under the temporary directory, removed in a `defer` however the test ends, then checked gone;
// both hold the same data key, through a mocked data key store. The crypto is real.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogSyncMergeTests {
    @Test func aVersionThatArrivesAndWinsIsHeldByTheOthersAndEachMarkIsSaved() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expectedEntries = [entry.replacingTriggers(with: Triggers([.stress]))]
        let expectedHeld: [MigraineLogRecord] = []
        let expectedResent = 1
        var actualAfterMarking: [MigraineLogRecord] = []
        var actualEntries: [MigraineEntry] = []
        var actualAfterReceiving: [MigraineLogRecord] = []
        var actualResent = 0
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            func store(_ url: URL, _ body: (any MigraineLogStore) async throws -> Void) async throws {
                try await withTestContainer {
                    Container.migraineLogFileStore.useProduction()
                    Container.dataKeyStore.register { dataKeys }
                    try await body(Container.migraineLogFileStore(url))
                }
            }
            var added: [MigraineLogRecord] = []
            try await store(phone) { sut in
                try await sut.append(entry).execute()
                added = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markSynced(added).execute()
            }
            try await store(phone) { sut in actualAfterMarking = try await sut.unsyncedRecords(limit: 10).execute() }
            // An earlier change here, not yet sent, which the pad's later one wins over.
            try await store(phone) { sut in try await sut.updateTriggers(of: entry, to: Triggers([.alcohol])).execute() }
            var edited: [MigraineLogRecord] = []
            try await store(pad) { sut in
                try await sut.receive(added).execute()
                try await sut.updateTriggers(of: entry, to: Triggers([.stress])).execute()
                edited = try await sut.unsyncedRecords(limit: 10).execute()
            }
            try await store(phone) { sut in try await sut.receive(edited).execute() }
            try await store(phone) { sut in
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                actualAfterReceiving = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markAllUnsynced().execute()
            }
            try await store(phone) { sut in actualResent = try await sut.unsyncedRecords(limit: 10).execute().count }
        }

        #expect(actualAfterMarking == expectedHeld)
        #expect(actualEntries == expectedEntries)
        #expect(actualAfterReceiving == expectedHeld)
        #expect(actualResent == expectedResent)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // iCloud sends a device's own version back when it fetches what it sent: the same version,
    // which the others hold.
    @Test func aStoresOwnVersionComingBackIsHeldByTheOthers() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expectedEntries = [entry]
        let expectedHeld: [MigraineLogRecord] = []
        var actualEntries: [MigraineEntry] = []
        var actualHeld: [MigraineLogRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                let own = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.receive(own).execute()
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                actualHeld = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actualEntries == expectedEntries)
        #expect(actualHeld == expectedHeld)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func ofTwoVersionsOfAnEntryInOneBatchTheLastWriterWins() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = [entry.replacingTriggers(with: Triggers([.caffeine]))]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let (first, second) = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(directory.appending(path: "Phone/MigraineLog.store"))
                try await sut.append(entry).execute()
                let first = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.updateTriggers(of: entry, to: Triggers([.caffeine])).execute()
                return (first, try await sut.unsyncedRecords(limit: 10).execute())
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(directory.appending(path: "Pad/MigraineLog.store"))
                // The later version first, as a fetch gives versions in no order of their own.
                try await sut.receive(second + first).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Laid out by hand in layout 4 with this version's model (SealedStoreVersion.swift), a deleted
    // byte that is neither 0 nor 1.
    @Test func anEntryWhoseDeletedByteIsNeitherZeroNorOneThrowsDamagedEntry() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let start = Date(timeIntervalSince1970: 1_797_206_430)
        let hour = Int((start.timeIntervalSince1970 / 3_600).rounded(.down))
        let label = Data("SealedMigraineEntry".utf8)
        let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(hour).bigEndian) { Data($0) }
        let startBytes = withUnsafeBytes(of: start.timeIntervalSinceReferenceDate.bitPattern.bigEndian) { Data($0) }
        let modifiedBytes = withUnsafeBytes(of: start.timeIntervalSinceReferenceDate.bitPattern.bigEndian) { Data($0) }
        // Layout, identifier, start, no end, no severity; a migraine with no location or name; no
        // triggers; the time it was changed; then the deleted byte.
        let header: Data = Data([4]) + Data(count: 16) + startBytes + Data(count: 10)
        let kind: Data = Data([1, 0, 0]) + Data(count: 64)
        let plaintext: Data = header + kind + Data(count: 66) + modifiedBytes + Data([2])
        let expected = MigraineLogError.damagedEntry
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                context.insert(SealedVersion.SealedMigraineEntry(
                    hour: hour,
                    keyIdentifier: dataKey.identifier,
                    sealed: try dataKey.seal(plaintext, authenticating: authenticatedData)
                ))
                try context.save()
            }

            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    _ = try await Container.migraineLogFileStore(url).entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(plaintext.count == 177)
        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

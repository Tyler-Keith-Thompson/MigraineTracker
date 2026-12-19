import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// The log's records as they travel between the person's devices: what goes out, what is marked
// once the others hold it, and how what arrives is merged. Two devices are two file stores, each in
// a directory of its own under the temporary directory, removed in a `defer` however the test ends,
// then checked gone; both hold the same data key, through a mocked data key store, as two devices
// that share it do. The crypto is real.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogSyncTests {
    @Test func anAppendedEntryGoesOutOnceAndNotAgainOnceMarkedSynced() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 7_200))
        let expectedFirst = 1
        let expectedHour = 2
        let expectedAfter: [MigraineLogRecord] = []
        var actualFirst: [MigraineLogRecord] = []
        var actualAfter: [MigraineLogRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()

                actualFirst = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markSynced(actualFirst).execute()
                actualAfter = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }
        let record = try #require(actualFirst.first)

        #expect(actualFirst.count == expectedFirst)
        #expect(!record.name.isEmpty)
        #expect(record.hour == expectedHour)
        #expect(record.keyIdentifier == dataKey.identifier)
        #expect(actualAfter == expectedAfter)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func unsyncedRecordsGivesNoMoreThanItsLimit() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let expected = [2, 0]
        var actual: [Int] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                for second in [1.0, 2.0, 3.0] {
                    try await sut.append(MigraineEntry(start: Date(timeIntervalSince1970: second))).execute()
                }

                actual.append(try await sut.unsyncedRecords(limit: 2).execute().count)
                actual.append(try await sut.unsyncedRecords(limit: 0).execute().count)
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A change made between the send and the word that it arrived goes out on the next send.
    @Test func aRecordChangedAfterItWentOutIsNotMarkedSyncedByTheOldVersion() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expectedNames: Int = 1
        var sent: [MigraineLogRecord] = []
        var actual: [MigraineLogRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                sent = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.updateTriggers(of: entry, to: Triggers([.stress])).execute()

                try await sut.markSynced(sent).execute()
                actual = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }
        let changed = try #require(actual.first)

        #expect(actual.count == expectedNames)
        #expect(changed.name == sent.first?.name)
        #expect(changed.sealed != sent.first?.sealed)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func anEntryWrittenOnOneDeviceReadsBackOnAnotherThatReceivesItsRecord() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let entry = MigraineEntry(
            id: UUID(),
            start: Date(timeIntervalSince1970: 1_797_206_430),
            end: nil,
            severity: nil,
            kind: .headache,
            triggers: Triggers([.caffeine])
        )
        let expected = [entry]
        let expectedUnsynced: [MigraineLogRecord] = []
        var actual: [MigraineEntry] = []
        var actualUnsynced: [MigraineLogRecord] = [MigraineLogRecord(name: "", hour: 0, keyIdentifier: Data(), sealed: Data())]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let records = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(phone)
                try await sut.append(entry).execute()
                return try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(pad)
                try await sut.receive(records).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                actualUnsynced = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actual == expected)
        #expect(actualUnsynced == expectedUnsynced)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aRecordReceivedTwiceIsKeptOnce() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = [entry]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let records = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(phone)
                try await sut.append(entry).execute()
                return try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(pad)
                try await sut.receive(records + records).execute()
                try await sut.receive(records).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The tombstone keeps the record's name, so it takes the entry's place on the other device, and
    // seals to an entry's length, so the ciphertext doesn't say an entry was deleted.
    @Test func aRemovalLeavesATombstoneThatGoesOutAndRemovesTheEntryOnTheOtherDevice() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expectedPhone: [MigraineEntry] = []
        let expectedPad: [MigraineEntry] = []
        // The nonce, the 177-byte plaintext and the tag, as for any entry.
        let expectedLength = 205
        var actualPhone: [MigraineEntry] = [entry]
        var actualPad: [MigraineEntry] = [entry]
        var added: [MigraineLogRecord] = []
        var tombstones: [MigraineLogRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(phone)
                try await sut.append(entry).execute()
                added = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markSynced(added).execute()

                try await sut.remove(entry).execute()
                tombstones = try await sut.unsyncedRecords(limit: 10).execute()
                actualPhone = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(pad)
                try await sut.receive(added).execute()
                try await sut.receive(tombstones).execute()
                actualPad = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }
        let tombstone = try #require(tombstones.first)

        #expect(actualPhone == expectedPhone)
        #expect(actualPad == expectedPad)
        #expect(tombstones.count == 1)
        #expect(tombstone.name == added.first?.name)
        #expect(tombstone.sealed.count == expectedLength)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The entry the other device still held comes back in a later send of its own; the tombstone
    // keeps it out, even when the entry arrives after.
    @Test func anEntryArrivingAfterItsTombstoneStaysDeleted() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected: [MigraineEntry] = []
        var actual: [MigraineEntry] = [entry]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let (added, tombstones) = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(phone)
                try await sut.append(entry).execute()
                let added = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.remove(entry).execute()
                return (added, try await sut.unsyncedRecords(limit: 10).execute())
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(pad)
                try await sut.receive(tombstones).execute()
                try await sut.receive(added).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Each device changes the entry's triggers; the change made later wins on both, whichever
    // arrives first, and the device whose own change lost takes the winner's.
    @Test func concurrentEditsResolveToTheLaterChangeOnBothDevices() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let earlier = Triggers([.stress])
        let later = Triggers([.poorSleep])
        let expected = [entry.replacingTriggers(with: later)]
        let expectedPadUnsynced = 1
        var actualPhone: [MigraineEntry] = []
        var actualPad: [MigraineEntry] = []
        var actualPadUnsynced = 0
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
            try await store(pad) { sut in try await sut.receive(added).execute() }
            var phoneEdit: [MigraineLogRecord] = []
            var padEdit: [MigraineLogRecord] = []
            try await store(phone) { sut in
                try await sut.updateTriggers(of: entry, to: earlier).execute()
                phoneEdit = try await sut.unsyncedRecords(limit: 10).execute()
            }
            try await store(pad) { sut in
                try await sut.updateTriggers(of: entry, to: later).execute()
                padEdit = try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await store(pad) { sut in
                try await sut.receive(phoneEdit).execute()
                actualPad = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                actualPadUnsynced = try await sut.unsyncedRecords(limit: 10).execute().count
            }
            try await store(phone) { sut in
                try await sut.receive(padEdit).execute()
                actualPhone = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualPhone == expected)
        #expect(actualPad == expected)
        #expect(actualPadUnsynced == expectedPadUnsynced)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A tombstone wins over a change made after it on another device: a deleted entry stays deleted.
    @Test func aTombstoneWinsOverALaterEditOnAnotherDevice() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected: [MigraineEntry] = []
        var actualPhone: [MigraineEntry] = [entry]
        var actualPad: [MigraineEntry] = [entry]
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
            }
            try await store(pad) { sut in try await sut.receive(added).execute() }
            var tombstones: [MigraineLogRecord] = []
            var edits: [MigraineLogRecord] = []
            try await store(phone) { sut in
                try await sut.remove(entry).execute()
                tombstones = try await sut.unsyncedRecords(limit: 10).execute()
            }
            try await store(pad) { sut in
                try await sut.updateTriggers(of: entry, to: Triggers([.alcohol])).execute()
                edits = try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await store(pad) { sut in
                try await sut.receive(tombstones).execute()
                actualPad = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            try await store(phone) { sut in
                try await sut.receive(edits).execute()
                actualPhone = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualPhone == expected)
        #expect(actualPad == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aRecordThatDoesNotOpenIsPassedOverAndTheRestAreKept() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let damaged = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let expected = [kept]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let records = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(phone)
                try await sut.append(kept).execute()
                let first = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markSynced(first).execute()
                try await sut.append(damaged).execute()
                let second = try #require(try await sut.unsyncedRecords(limit: 10).execute().first)
                var bytes = second.sealed
                bytes[bytes.startIndex + 20] ^= 0x01
                return first + [MigraineLogRecord(name: second.name, hour: second.hour, keyIdentifier: second.keyIdentifier, sealed: bytes)]
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(pad)
                try await sut.receive(records).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aRecordUnderAKeyThisDeviceDoesNotHoldThrowsWrongDataKeyAndNothingIsKept() async throws {
        let phoneKeys = MockDataKeyStore()
        given(phoneKeys).dataKey().willReturn(DataKey())
        let padKey = DataKey()
        let padKeys = MockDataKeyStore()
        given(padKeys)
            .dataKey().willReturn(padKey)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let expected = MigraineLogError.wrongDataKey
        let expectedEntries: [MigraineEntry] = []
        var actual: MigraineLogError?
        var actualEntries: [MigraineEntry] = [MigraineEntry(start: .distantPast)]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let records = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { phoneKeys }
                let sut = Container.migraineLogFileStore(phone)
                try await sut.append(MigraineEntry(start: Date(timeIntervalSince1970: 1))).execute()
                return try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { padKeys }
                let sut = Container.migraineLogFileStore(pad)
                do {
                    try await sut.receive(records).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func markAllUnsyncedSendsEveryRecordAgain() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        var sent: [MigraineLogRecord] = []
        var actual: [MigraineLogRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(MigraineEntry(start: Date(timeIntervalSince1970: 1))).execute()
                try await sut.append(MigraineEntry(start: Date(timeIntervalSince1970: 2))).execute()
                sent = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markSynced(sent).execute()

                try await sut.markAllUnsynced().execute()
                actual = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(Set(actual) == Set(sent))
        #expect(sent.count == 2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A store from before records were synced keeps its records unnamed; each takes a name as it
    // first goes out, and keeps it.
    @Test func aRecordKeptBeforeRecordsWereNamedIsNamedWhenItFirstGoesOut() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let start = Date(timeIntervalSince1970: 1_797_206_430)
        let hour = Int((start.timeIntervalSince1970 / 3_600).rounded(.down))
        let label = Data("SealedMigraineEntry".utf8)
        let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(hour).bigEndian) { Data($0) }
        // A migraine in layout 1, with no end or severity.
        let startBytes = withUnsafeBytes(of: start.timeIntervalSinceReferenceDate.bitPattern.bigEndian) { Data($0) }
        let plaintext: Data = Data([1]) + Data(count: 16) + startBytes + Data(count: 10)
        var first: [MigraineLogRecord] = []
        var second: [MigraineLogRecord] = []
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

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                first = try await Container.migraineLogFileStore(url).unsyncedRecords(limit: 10).execute()
            }
            // Reopened, so the name was saved to the file rather than held in memory.
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                second = try await Container.migraineLogFileStore(url).unsyncedRecords(limit: 10).execute()
            }
        }
        let name = try #require(first.first?.name)

        #expect(!name.isEmpty)
        #expect(second.first?.name == name)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeOpenedThrowsCannotOpenStoreFromEachSyncCall() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        // A store under a plain file, which can't hold a directory: SwiftData can't create it.
        let blocker = directory.appending(path: "NotADirectory")
        let url = blocker.appending(path: "MigraineLog.store")
        let record = MigraineLogRecord(name: "a", hour: 0, keyIdentifier: Data(), sealed: Data())
        let expected = [MigraineLogError](repeating: .cannotOpenStore, count: 4)
        var actual: [MigraineLogError?] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("not a directory".utf8).write(to: blocker)
            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                let calls: [any AsynchronousUnitOfWork<Void>] = [
                    sut.unsyncedRecords(limit: 1).map { _ in },
                    sut.markSynced([record]),
                    sut.receive([record]),
                    sut.markAllUnsynced()
                ]
                for call in calls {
                    do {
                        try await call.execute()
                        actual.append(nil)
                    } catch {
                        actual.append(error as? MigraineLogError)
                    }
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

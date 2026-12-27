import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// The log keeps an entry once, however often it is appended: a screen's save can be started again
// for one tap. The crypto is real; only the data key store, which reaches the Keychain, is a mock. A
// test that needs a file keeps its store in a directory of its own under the temporary directory,
// removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogAppendOnceTests {
    @Test func anEntryAppendedTwiceIsKeptOnce() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 5))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.append(entry).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    // The start moves within its hour, where the log looks for the entry.
    @Test func anEntryChangedSinceKeepsItsChangesWhenAppendedAgain() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 3_700))
            let newStart = Date(timeIntervalSince1970: 7_000)
            let triggers = Triggers([.stress])
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [entry.replacingTriggers(with: triggers).replacingKind(with: .headache).replacingStart(with: newStart)]

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.updateTriggers(of: entry, to: triggers).execute()
            try await sut.updateKind(of: entry, to: .headache).execute()
            try await sut.updateStart(of: entry, to: newStart).execute()
            let before = try await sut.entries(in: interval).execute()
            try await sut.append(entry).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
            #expect(actual.map(\.changedAt) == before.map(\.changedAt))
        }
    }

    @Test func aRemovedEntryStaysRemovedWhenAppendedAgain() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entry = MigraineEntry(start: Date(timeIntervalSince1970: 5))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [MigraineEntry] = []
            let expectedRecords = 1

            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()
            try await sut.remove(entry).execute()
            try await sut.append(entry).execute()
            let actual = try await sut.entries(in: interval).execute()
            let actualRecords = try await sut.unsyncedRecords(limit: 10).execute().count

            #expect(actual == expected)
            #expect(actualRecords == expectedRecords)
        }
    }

    // Many entries, each appended twice side by side, so that some pairs do overlap.
    @Test func twoAppendsOfOneEntryAtOnceKeepOneCopy() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entries = (0 ..< 20).map { MigraineEntry(start: Date(timeIntervalSince1970: Double($0))) }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = entries

            let sut = Container.migraineLogStore()
            for entry in entries {
                async let first: Void = sut.append(entry).execute()
                async let second: Void = sut.append(entry).execute()
                _ = try await (first, second)
            }
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    /// A record this device can't open.
    enum UnopenedRecord: CaseIterable {
        /// Sealed under a key held, then damaged.
        case damaged
        /// Sealed under a key this device doesn't hold.
        case underAnotherKey
    }

    // A read of the hour throws while it holds such a record, so the new entry is read back on a
    // second device, from the records sealed under the key both hold; it passes the damaged one over.
    @Test(arguments: UnopenedRecord.allCases)
    func aNewEntryIsKeptWhenAnotherRecordInItsHourCannotBeOpened(_ unopened: UnopenedRecord) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/MigraineLog.store")
        let pad = directory.appending(path: "Pad/MigraineLog.store")
        let key = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(key)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
        // In an earlier hour, as the store opens by its earliest record.
        let earlier = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 7_300))
        let expected = [earlier, entry]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(phone).append(earlier).execute()
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: phone, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                context.insert(SealedVersion.SealedMigraineEntry(
                    hour: 2,
                    keyIdentifier: unopened == .damaged ? key.identifier : DataKey().identifier,
                    sealed: Data(count: 205)
                ))
                try context.save()
            }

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
                let other = Container.migraineLogFileStore(pad)
                try await other.receive(records.filter { $0.keyIdentifier == key.identifier }).execute()
                actual = try await other.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func anEntrySealedUnderAnEarlierKeyStillHeldIsNotKeptAgainUnderTheCurrentOne() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let earlierKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(earlierKey)
        let both = MockDataKeyStore()
        given(both)
            .dataKey().willReturn(DataKey())
            .dataKey(identifiedBy: .value(earlierKey.identifier)).willReturn(earlierKey)
        let expected = [entry]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { both }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// Changing an entry's start in the file store: the change is written to the file, and the record is
// sealed again under the key it names. The crypto is real; only the data key store, which reaches
// the Keychain, is a mock. Each test keeps its store in a directory of its own under the temporary
// directory, removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogStartFileStoreTests {
    @Test func aChangedStartIsKeptWhenTheStoreIsReopened() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let start = Date(timeIntervalSince1970: 7_260)
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [entry.replacingStart(with: start)]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                try await sut.updateStart(of: entry, to: start).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actual = try await Container.migraineLogFileStore(url).entries(in: interval).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Sealed again under the key it names, the entry still opens on a device that holds that key
    // alone, as the device that sealed it first may.
    @Test func anEntrySealedUnderAnEarlierKeyHasItsStartChangedUnderThatKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let start = Date(timeIntervalSince1970: 7_260)
        let earlierKey = DataKey()
        let currentKey = DataKey()
        let earlierOnly = MockDataKeyStore()
        given(earlierOnly).dataKey().willReturn(earlierKey)
        let both = MockDataKeyStore()
        given(both)
            .dataKey().willReturn(currentKey)
            .dataKey(identifiedBy: .value(earlierKey.identifier)).willReturn(earlierKey)
        let expectedStarts = [start]
        let expectedKeys = [earlierKey.identifier]
        var actualStarts: [Date] = []
        var actualKeys: [Data] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { earlierOnly }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { both }
                try await Container.migraineLogFileStore(url).updateStart(of: entry, to: start).execute()
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { earlierOnly }
                actualStarts = try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    .map(\.start)
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                actualKeys = try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).map(\.keyIdentifier)
            }
        }

        #expect(actualStarts == expectedStarts)
        #expect(actualKeys == expectedKeys)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

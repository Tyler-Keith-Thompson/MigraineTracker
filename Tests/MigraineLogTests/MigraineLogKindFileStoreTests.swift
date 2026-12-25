import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// Changing an entry's kind in the file store: the record is sealed again under the key it names.
// The crypto is real; only the data key store, which reaches the Keychain, is a mock. The store is
// kept in a directory of its own under the temporary directory, removed in a `defer` however the
// test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogKindFileStoreTests {
    // Sealed again under the key it names, the entry still opens on a device that holds that key
    // alone, as the device that sealed it first may.
    @Test func anEntrySealedUnderAnEarlierKeyHasItsKindChangedUnderThatKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let earlierKey = DataKey()
        let currentKey = DataKey()
        let earlierOnly = MockDataKeyStore()
        given(earlierOnly).dataKey().willReturn(earlierKey)
        let both = MockDataKeyStore()
        given(both)
            .dataKey().willReturn(currentKey)
            .dataKey(identifiedBy: .value(earlierKey.identifier)).willReturn(earlierKey)
        let expectedKinds = [PainKind.backPain]
        let expectedKeys = [earlierKey.identifier]
        var actualKinds: [PainKind] = []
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
                try await Container.migraineLogFileStore(url).updateKind(of: entry, to: .backPain).execute()
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { earlierOnly }
                actualKinds = try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    .map(\.kind)
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                actualKeys = try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).map(\.keyIdentifier)
            }
        }

        #expect(actualKinds == expectedKinds)
        #expect(actualKeys == expectedKeys)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

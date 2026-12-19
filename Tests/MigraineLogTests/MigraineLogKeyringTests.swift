import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// A device can hold more than one data key once another of the person's devices shares one, and the
// current key, which new entries are sealed under, can change then. Each record names its key, so
// one sealed under any key the device holds still opens, and a change to it is sealed under the key
// it names. The crypto is real; only the data key store, which reaches the Keychain, is a mock. Each
// test keeps its store in a directory of its own under the temporary directory, removed in a
// `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogKeyringTests {
    @Test func entriesSealedUnderAnEarlierKeyStillHeldReadBesideThoseSealedUnderTheCurrentOne() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let earlier = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let later = MigraineEntry(start: Date(timeIntervalSince1970: 7_200))
        let earlierKey = DataKey()
        let currentKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(earlierKey)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willReturn(currentKey)
            .dataKey(identifiedBy: .value(earlierKey.identifier)).willReturn(earlierKey)
        let expectedEntries = [earlier, later]
        let expectedKeys = [earlierKey.identifier, currentKey.identifier]
        var actualEntries: [MigraineEntry] = []
        var actualKeys: [Data] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(earlier).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(later).execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            let container = try ModelContainer(
                for: SealedVersion.SealedMigraineEntry.self,
                configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
            )
            actualKeys = try ModelContext(container)
                .fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>(sortBy: [SortDescriptor(\.hour)]))
                .map(\.keyIdentifier)
        }

        #expect(actualEntries.sorted { $0.start < $1.start } == expectedEntries)
        #expect(actualKeys == expectedKeys)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Sealed again under the key it names, the entry still opens on a device that holds that key
    // alone, as the device that sealed it first may.
    @Test func anEntrySealedUnderAnEarlierKeyHasItsTriggersChangedUnderThatKeyAndCanBeRemoved() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let triggers = Triggers([.stress])
        let earlierKey = DataKey()
        let currentKey = DataKey()
        let earlierOnly = MockDataKeyStore()
        given(earlierOnly).dataKey().willReturn(earlierKey)
        let both = MockDataKeyStore()
        given(both)
            .dataKey().willReturn(currentKey)
            .dataKey(identifiedBy: .value(earlierKey.identifier)).willReturn(earlierKey)
        let expectedTriggers = [triggers]
        let expectedKeys = [earlierKey.identifier]
        let expectedAfterRemoval: [MigraineEntry] = []
        var actualTriggers: [Triggers] = []
        var actualKeys: [Data] = []
        var actualAfterRemoval: [MigraineEntry] = []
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
                try await Container.migraineLogFileStore(url).updateTriggers(of: entry, to: triggers).execute()
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { earlierOnly }
                actualTriggers = try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    .map(\.triggers)
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                actualKeys = try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).map(\.keyIdentifier)
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { both }
                let sut = Container.migraineLogFileStore(url)
                try await sut.remove(entry).execute()
                actualAfterRemoval = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualTriggers == expectedTriggers)
        #expect(actualKeys == expectedKeys)
        #expect(actualAfterRemoval == expectedAfterRemoval)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

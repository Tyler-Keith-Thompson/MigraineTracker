import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// What changing an entry's triggers in the file store throws when the store can't be opened, read or
// written, or an entry filed beside it won't open, and that nothing changes then. The crypto is
// real; only the data key store, which reaches the Keychain, is a mock. Each test keeps its store in
// a directory of its own under the temporary directory, removed in a `defer` however the test ends,
// then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogTriggerFileStoreTests {
    @Test func changedTriggersAreKeptWhenTheStoreIsReopened() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let triggers = Triggers([.poorSleep, .strongSmell], other: try TriggerName("Perfume"))
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [entry.replacingTriggers(with: triggers)]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                try await sut.updateTriggers(of: entry, to: triggers).execute()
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

    // In place: the store holds one record for the entry after the change, as before it.
    @Test func changedTriggersAreSealedInTheEntrysOwnRecord() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = 1
        var actual: Int?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                try await sut.updateTriggers(of: entry, to: Triggers([.stress])).execute()
            }
            // Read with this version's model (SealedStoreVersion.swift).
            let container = try ModelContainer(
                for: SealedVersion.SealedMigraineEntry.self,
                configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
            )
            actual = try ModelContext(container).fetchCount(FetchDescriptor<SealedVersion.SealedMigraineEntry>())
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeOpenedThrowsCannotOpenStoreFromUpdateTriggers() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        // A store under a plain file, which can't hold a directory: SwiftData can't create it.
        let blocker = directory.appending(path: "NotADirectory")
        let url = blocker.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = MigraineLogError.cannotOpenStore
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("not a directory".utf8).write(to: blocker)
            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }

                let sut = Container.migraineLogFileStore(url)
                do {
                    try await sut.updateTriggers(of: entry, to: Triggers([.stress])).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeWrittenThrowsCannotSaveAndKeepsTheTriggersItHad() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedError = MigraineLogError.cannotSave
        let expectedEntries = [entry]
        var actualError: MigraineLogError?
        var actualEntries: [MigraineEntry] = []
        do {
            defer {
                // Writable again, or the directory's files couldn't be removed.
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
                try? FileManager.default.removeItem(at: directory)
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }
            // Read-only files in a read-only directory: SwiftData reopens the store read-only.
            for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: directory.appending(path: name).path)
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }

                let sut = Container.migraineLogFileStore(url)
                do {
                    try await sut.updateTriggers(of: entry, to: Triggers([.stress])).execute()
                } catch {
                    actualError = error as? MigraineLogError
                }
                // Read through the same context: a change left pending would show here.
                actualEntries = try await sut.entries(in: interval).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeReadThrowsCannotFetchFromUpdateTriggers() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expected = MigraineLogError.cannotFetch
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                // The open store's files overwritten with bytes that aren't SQLite: its next read
                // finds no database.
                for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                    let file = try FileHandle(forWritingTo: directory.appending(path: name))
                    try file.write(contentsOf: Data(repeating: 0x41, count: 8_192))
                    try file.close()
                }

                do {
                    try await sut.updateTriggers(of: entry, to: Triggers([.stress])).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The damaged record shares the hour of the one to change, so it can't be told apart from it;
    // the update throws and changes neither, as the hour's sealed records after a later save show.
    @Test func aDamagedEntryInTheSameHourThrowsDamagedEntryAndNothingChanges() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let neighbor = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let later = MigraineEntry(start: Date(timeIntervalSince1970: 7_200))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedError = MigraineLogError.damagedEntry
        var expectedRecords: Set<Data> = []
        var actualError: MigraineLogError?
        var actualRecords: Set<Data> = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                try await sut.append(neighbor).execute()
            }
            // One bit of the later record's ciphertext flipped, with this version's model
            // (SealedStoreVersion.swift). A fetch with no order gives SQLite's, the order they were
            // written in, so the update opens the entry it changes before the damaged one.
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let stored = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).last)
                var sealed = stored.sealed
                sealed[sealed.startIndex + 20] ^= 0x01
                stored.sealed = sealed
                try context.save()
                expectedRecords = Set(try context.fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).map(\.sealed))
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                do {
                    try await sut.updateTriggers(of: entry, to: Triggers([.stress])).execute()
                } catch {
                    actualError = error as? MigraineLogError
                }
                // A save through the same store after it, which would write any change the update
                // had left pending.
                try await sut.append(later).execute()
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let records = try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>())
                actualRecords = Set(records.filter { $0.hour == 0 }.map(\.sealed))
            }
        }

        #expect(actualError == expectedError)
        #expect(actualRecords == expectedRecords)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func anEntrySealedUnderAnotherKeyInTheSameHourThrowsWrongDataKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let other = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
            .dataKey(identifiedBy: .any).willThrow(.missing)
        let expected = MigraineLogError.wrongDataKey
        var actual: MigraineLogError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                try await sut.append(other).execute()
            }
            // A record's key identifier made another key's, with this version's model
            // (SealedStoreVersion.swift). Both are filed in the one hour, so whichever it is, the
            // update (or the store's check when it opens, which reads one record) finds it.
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let later = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).last)
                later.keyIdentifier = DataKey().identifier
                try context.save()
            }

            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    try await Container.migraineLogFileStore(url).updateTriggers(of: entry, to: Triggers([.stress])).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

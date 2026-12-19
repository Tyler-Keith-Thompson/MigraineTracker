import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// What a removal from the file store throws when the store can't be opened, read or written, or an
// entry filed beside the one to remove won't open, and that it removes nothing then. The crypto is
// real; only the data key store, which reaches the Keychain, is a mock. Each test keeps its
// store in a directory of its own under the temporary directory, removed in a `defer` however the
// test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogRemoveFileStoreTests {
    @Test func aRemovalIsKeptWhenTheStoreIsReopened() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let removed = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let kept = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [kept]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(removed).execute()
                try await sut.append(kept).execute()
                try await sut.remove(removed).execute()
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

    @Test func aStoreThatCannotBeOpenedThrowsCannotOpenStoreFromRemove() async throws {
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
                    try await sut.remove(entry).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeWrittenThrowsCannotSaveAndKeepsTheEntry() async throws {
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
                    try await sut.remove(entry).execute()
                } catch {
                    actualError = error as? MigraineLogError
                }
                // Read through the same context: a deletion left pending would hide the entry here.
                actualEntries = try await sut.entries(in: interval).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeReadThrowsCannotFetchFromRemove() async throws {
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
                    try await sut.remove(entry).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The damaged record shares the hour of the one to remove, so it can't be told apart from it;
    // the removal throws and removes neither, as the store's record count shows after a later save.
    @Test func aDamagedEntryInTheSameHourThrowsDamagedEntryAndNothingIsRemoved() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let neighbor = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let later = MigraineEntry(start: Date(timeIntervalSince1970: 7_200))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedError = MigraineLogError.damagedEntry
        let expectedRecords = 3
        var actualError: MigraineLogError?
        var actualRecords: Int?
        var expectedSealed: Data?
        var actualSealed: Data?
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
            // (SealedStoreVersion.swift). Both are filed in the one hour, so the removal can't open
            // every record it must look at. A fetch with no order gives SQLite's, the order they
            // were written in, so the removal opens the entry it removes before the damaged one.
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                expectedSealed = try context.fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).first?.sealed
                let stored = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).last)
                var sealed = stored.sealed
                sealed[sealed.startIndex + 20] ^= 0x01
                stored.sealed = sealed
                try context.save()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                do {
                    try await sut.remove(entry).execute()
                } catch {
                    actualError = error as? MigraineLogError
                }
                // A save through the same store after it, which would write any deletion the
                // removal had left pending.
                try await sut.append(later).execute()
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                actualRecords = try context.fetchCount(FetchDescriptor<SealedVersion.SealedMigraineEntry>())
                // The entry's own record as it was, not sealed again as a tombstone.
                actualSealed = try context.fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).first?.sealed
            }
        }

        #expect(actualError == expectedError)
        #expect(actualSealed == expectedSealed)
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
            // removal (or the store's check when it opens, which reads one record) finds it.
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
                    try await Container.migraineLogFileStore(url).remove(entry).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

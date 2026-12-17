import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// Removing every entry: from the default store, kept in memory, and from the file store, whose
// failures and damaged entries need a file. The file tests keep their store in a directory of their
// own under the temporary directory, removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogRemoveAllTests {
    @Test func removingAllLeavesNoEntry() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let entries = [10, 7_200, 90_000].map { MigraineEntry(start: Date(timeIntervalSince1970: Double($0))) }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [MigraineEntry] = []

            let sut = Container.migraineLogStore()
            for entry in entries {
                try await sut.append(entry).execute()
            }
            try await sut.removeAll().execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func removingAllFromAnEmptyLogLeavesItEmpty() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [MigraineEntry] = []

            let sut = Container.migraineLogStore()
            try await sut.removeAll().execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func entriesAppendedAfterRemovingAllAreKept() async throws {
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let removed = MigraineEntry(start: Date(timeIntervalSince1970: 1))
            let kept = MigraineEntry(start: Date(timeIntervalSince1970: 2))
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [kept]

            let sut = Container.migraineLogStore()
            try await sut.append(removed).execute()
            try await sut.removeAll().execute()
            try await sut.append(kept).execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aRemovalIsKeptWhenTheFileStoreIsReopened() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected: [MigraineEntry] = []
        var actual = [entry]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                try await sut.removeAll().execute()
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

    // A damaged entry fails every read of its hour, so removing it is the one way to have the log
    // readable again.
    @Test func aDamagedEntryIsRemovedWithTheRest() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let damaged = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedEntries: [MigraineEntry] = []
        let expectedRecords = 0
        var actualEntries = [entry]
        var actualRecords: Int?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()
                try await sut.append(damaged).execute()
            }
            // One bit of the later record's ciphertext flipped, with this version's model
            // (SealedStoreVersion.swift).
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
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.removeAll().execute()
                actualEntries = try await sut.entries(in: interval).execute()
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                actualRecords = try ModelContext(container).fetchCount(FetchDescriptor<SealedVersion.SealedMigraineEntry>())
            }
        }

        #expect(actualEntries == expectedEntries)
        #expect(actualRecords == expectedRecords)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeOpenedThrowsCannotOpenStoreFromRemoveAll() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        // A store under a plain file, which can't hold a directory: SwiftData can't create it.
        let blocker = directory.appending(path: "NotADirectory")
        let url = blocker.appending(path: "MigraineLog.store")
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
                    try await sut.removeAll().execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeWrittenThrowsCannotSaveAndKeepsEveryEntry() async throws {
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
                    try await sut.removeAll().execute()
                } catch {
                    actualError = error as? MigraineLogError
                }
                // Read through the same store, whose context a removal left half done would show.
                actualEntries = try await sut.entries(in: interval).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

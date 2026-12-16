import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import Testing

// Each test keeps its store in a directory of its own under the temporary directory, removes it
// in a `defer` however the test ends, then checks that it is gone.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogFileStoreTests {
    @Test func entriesAppendedOutOfOrderComeBackEarliestFirstAfterTheStoreIsReopened() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entries = [1_700_000_300, 1_700_000_100, 1_700_000_200].map { MigraineEntry(start: Date(timeIntervalSince1970: Double($0))) }
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [entries[1], entries[2], entries[0]]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                for entry in entries {
                    try await sut.append(entry).execute()
                }
            }

            actual = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                return try await sut.entries(in: interval).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aReopenedStoreKeepsEveryAppendAndAddsToThem() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let first = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let second = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [first, second]
        var actual: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(url).append(first).execute()
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(url).append(second).execute()
            }

            actual = try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                return try await sut.entries(in: interval).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func storesInDifferentFilesKeepTheirOwnEntries() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected: [MigraineEntry] = []
        var actual: [MigraineEntry] = [entry]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(directory.appending(path: "One.store")).append(entry).execute()
                let sut = Container.migraineLogFileStore(directory.appending(path: "Two.store"))
                actual = try await sut.entries(in: interval).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeOpenedThrowsCannotOpenStoreFromAppend() async throws {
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
                    try await sut.append(entry).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeOpenedThrowsCannotOpenStoreFromEntries() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        // A store under a plain file, which can't hold a directory: SwiftData can't create it.
        let blocker = directory.appending(path: "NotADirectory")
        let url = blocker.appending(path: "MigraineLog.store")
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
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
                    _ = try await sut.entries(in: interval).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeWrittenThrowsCannotSaveAndKeepsNothingOfTheEntry() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let refused = MigraineEntry(start: Date(timeIntervalSince1970: 2))
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedError = MigraineLogError.cannotSave
        let expectedEntries = [kept]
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
                try await Container.migraineLogFileStore(url).append(kept).execute()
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
                    try await sut.append(refused).execute()
                } catch {
                    actualError = error as? MigraineLogError
                }
                actualEntries = try await sut.entries(in: interval).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeReadThrowsCannotFetch() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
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
                    _ = try await sut.entries(in: interval).execute()
                } catch {
                    actual = error as? MigraineLogError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

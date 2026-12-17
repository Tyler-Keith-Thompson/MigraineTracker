import Afluent
import DependencyInjection
import Foundation
import Testing
import WatchTransfer

// The identifiers of the migraines the iPhone received, in memory and in a file. Each file test keeps
// its file in a directory of its own under the temporary directory, removed in a `defer` however the
// test ends.
@Suite(.timeLimit(.minutes(1)))
struct ReceivedMigraineIDsTests {
    @Test func anIdentifierNeverInsertedIsNotContained() async throws {
        try await withTestContainer {
            Container.receivedMigraineIDs.useProduction()

            let sut = Container.receivedMigraineIDs()
            let actual = try await sut.contains(UUID()).execute()

            #expect(!actual)
        }
    }

    @Test func anInsertedIdentifierIsContainedAndNoOther() async throws {
        try await withTestContainer {
            Container.receivedMigraineIDs.useProduction()
            let id = UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16))
            let other = UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 17))

            let sut = Container.receivedMigraineIDs()
            try await sut.insert(id).execute()
            let actual = try await sut.contains(id).execute()
            let actualOther = try await sut.contains(other).execute()

            #expect(actual)
            #expect(!actualOther)
        }
    }

    @Test func identifiersInsertedIntoTheFileAreContainedWhenTheFileIsReadAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "ReceivedMigraineIDsTests-\(UUID().uuidString)")
        let url = directory.appending(path: "nested/ReceivedMigraineIDs")
        let ids = [UUID(), UUID(), UUID()]
        let never = UUID()
        defer { try? FileManager.default.removeItem(at: directory) }
        try await withTestContainer {
            Container.receivedMigraineIDsFile.useProduction()
            let writer = Container.receivedMigraineIDsFile(url)
            for id in ids {
                try await writer.insert(id).execute()
            }
            // The same identifier twice is kept once.
            try await writer.insert(ids[0]).execute()
        }
        let expected = [true, true, true]
        let expectedBytes = ids.count * 16

        try await withTestContainer {
            Container.receivedMigraineIDsFile.useProduction()

            let sut = Container.receivedMigraineIDsFile(url)
            var actual: [Bool] = []
            for id in ids {
                actual.append(try await sut.contains(id).execute())
            }
            let actualNever = try await sut.contains(never).execute()
            let actualBytes = try Data(contentsOf: url).count

            #expect(actual == expected)
            #expect(!actualNever)
            #expect(actualBytes == expectedBytes)
        }
    }

    @Test func aFileThatDoesNotExistYetHoldsNoIdentifiers() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "ReceivedMigraineIDsTests-\(UUID().uuidString)")
        let url = directory.appending(path: "ReceivedMigraineIDs")
        defer { try? FileManager.default.removeItem(at: directory) }
        try await withTestContainer {
            Container.receivedMigraineIDsFile.useProduction()

            let sut = Container.receivedMigraineIDsFile(url)
            let actual = try await sut.contains(UUID()).execute()

            #expect(!actual)
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test func bytesPastTheLastWholeIdentifierAreIgnored() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "ReceivedMigraineIDsTests-\(UUID().uuidString)")
        let url = directory.appending(path: "ReceivedMigraineIDs")
        let id = UUID(uuid: (1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16))
        let partial = UUID(uuid: (9, 9, 9, 9, 9, 9, 9, 9, 0, 0, 0, 0, 0, 0, 0, 0))
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 9, 9, 9, 9, 9, 9, 9, 9]).write(to: url)
        try await withTestContainer {
            Container.receivedMigraineIDsFile.useProduction()

            let sut = Container.receivedMigraineIDsFile(url)
            let actual = try await sut.contains(id).execute()
            let actualPartial = try await sut.contains(partial).execute()

            #expect(actual)
            #expect(!actualPartial)
        }
    }

    @Test func aFileThatCannotBeReadThrowsCannotRead() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "ReceivedMigraineIDsTests-\(UUID().uuidString)")
        // A directory where the file should be: it exists, and can't be read as one.
        let url = directory.appending(path: "ReceivedMigraineIDs")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        await withTestContainer {
            Container.receivedMigraineIDsFile.useProduction()

            let sut = Container.receivedMigraineIDsFile(url)

            await #expect(throws: ReceivedMigraineIDsError.cannotRead) {
                try await sut.contains(UUID()).execute()
            }
            await #expect(throws: ReceivedMigraineIDsError.cannotRead) {
                try await sut.insert(UUID()).execute()
            }
        }
    }

    @Test func anIdentifierThatCannotBeWrittenThrowsCannotSaveAndIsNotContained() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "ReceivedMigraineIDsTests-\(UUID().uuidString)")
        // A file where the file's directory should be, so neither can be made.
        let blocker = directory.appending(path: "blocker")
        let url = blocker.appending(path: "ReceivedMigraineIDs")
        let id = UUID()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data([1]).write(to: blocker)
        try await withTestContainer {
            Container.receivedMigraineIDsFile.useProduction()

            let sut = Container.receivedMigraineIDsFile(url)
            await #expect(throws: ReceivedMigraineIDsError.cannotSave) {
                try await sut.insert(id).execute()
            }
            let actual = try await sut.contains(id).execute()

            #expect(!actual)
        }
    }
}

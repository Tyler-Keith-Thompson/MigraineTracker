import CloudSync
import DependencyInjection
import Foundation
import Testing

// Where the sync keeps its state: in memory by default, and in a file the app registers, each test
// keeping its file in a directory of its own under the temporary directory, removed in a `defer`
// however the test ends, then checked gone.
@Suite
struct SyncStateStoreTests {
    @Test func theStateInMemoryReadsBackWhatWasLastWritten() throws {
        let expected: [Data?] = [nil, Data([2])]

        let actual = try withTestContainer {
            Container.syncStateStore.useProduction()
            let sut = Container.syncStateStore()
            let before = try sut.read()
            try sut.write(Data([1]))
            try sut.write(Data([2]))
            return [before, try sut.read()]
        }

        #expect(actual == expected)
    }

    @Test func theStateInAFileReadsBackWhatWasLastWrittenAndIsLeftOutOfBackups() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Sync/Sync.state")
        let expected: [Data?] = [nil, Data([2])]
        var actual: [Data?] = []
        var excluded: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try withTestContainer {
                Container.syncStateFile.useProduction()
                let sut = Container.syncStateFile(url)
                actual.append(try sut.read())
                try sut.write(Data([1]))
                try sut.write(Data([2]))
                actual.append(try sut.read())
            }
            excluded = try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }

        #expect(actual == expected)
        #expect(excluded == true)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStateFileThatCannotBeReadThrowsCannotRead() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        // A directory where the file would be: it exists, and can't be read as one.
        let url = directory.appending(path: "Sync.state")
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)

            withTestContainer {
                Container.syncStateFile.useProduction()
                let sut = Container.syncStateFile(url)
                #expect(throws: SyncStateStoreError.cannotRead) { try sut.read() }
            }
        }

        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStateFileThatCannotBeWrittenThrowsCannotWrite() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "CloudSyncTests-\(UUID().uuidString)")
        // A file under a plain file, which can't hold a directory.
        let blocker = directory.appending(path: "NotADirectory")
        let url = blocker.appending(path: "Sync.state")
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("not a directory".utf8).write(to: blocker)

            withTestContainer {
                Container.syncStateFile.useProduction()
                let sut = Container.syncStateFile(url)
                #expect(throws: SyncStateStoreError.cannotWrite) { try sut.write(Data([1])) }
            }
        }

        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

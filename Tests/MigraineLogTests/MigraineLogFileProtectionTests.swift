import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import Testing

// The Data Protection class of the store's directory and files, and their backup flag. macOS keeps
// and reports the class as iOS does, and gives new files Complete Until First User Authentication by
// default, so each test starts the directory, and any store file, at another class. The test keeps
// its store in a directory of its own under the temporary directory, removed in a `defer` however
// the test ends, then checked gone.
// Left out of the simulators' runs (the watch's, WATCH_SIMULATOR_TESTS): a simulator reports no
// protection class for any file, so only the Mac, and a device, can show the one the store sets.
#if !targetEnvironment(simulator)
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogFileProtectionTests {
    @Test func theStoresDirectoryAndFilesAreProtectedUntilTheFirstUnlock() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected: [String: FileProtectionType] = [
            ".": .completeUntilFirstUserAuthentication,
            "MigraineLog.store": .completeUntilFirstUserAuthentication,
            "MigraineLog.store-shm": .completeUntilFirstUserAuthentication,
            "MigraineLog.store-wal": .completeUntilFirstUserAuthentication
        ]
        var actual: [String: FileProtectionType] = [:]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUnlessOpen]
            )
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(url).append(entry).execute()

                for name in [".", "MigraineLog.store", "MigraineLog.store-shm", "MigraineLog.store-wal"] {
                    let attributes = try FileManager.default.attributesOfItem(atPath: directory.appending(path: name).path)
                    actual[name] = attributes[.protectionKey] as? FileProtectionType
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test(.enabled(if: HostFileSystem.keepsProtectionClasses, "The host keeps no protection class"))
    func storeFilesKeptAtAnotherClassAreProtectedUntilTheFirstUnlockWhenTheStoreOpens() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected: [String: FileProtectionType] = [
            "MigraineLog.store": .completeUntilFirstUserAuthentication,
            "MigraineLog.store-shm": .completeUntilFirstUserAuthentication,
            "MigraineLog.store-wal": .completeUntilFirstUserAuthentication
        ]
        var actual: [String: FileProtectionType] = [:]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }
            for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                try FileManager.default.setAttributes(
                    [.protectionKey: FileProtectionType.completeUnlessOpen],
                    ofItemAtPath: directory.appending(path: name).path
                )
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                _ = try await Container.migraineLogFileStore(url).entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                    let attributes = try FileManager.default.attributesOfItem(atPath: directory.appending(path: name).path)
                    actual[name] = attributes[.protectionKey] as? FileProtectionType
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test(.enabled(if: HostFileSystem.keepsBackupExclusion, "The host keeps no backup flag"))
    func theStoresFilesAreLeftOutOfBackups() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected: [String: Bool] = [
            "MigraineLog.store": true,
            "MigraineLog.store-shm": true,
            "MigraineLog.store-wal": true
        ]
        var actual: [String: Bool] = [:]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.migraineLogFileStore(url).append(entry).execute()

                for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                    let values = try directory.appending(path: name).resourceValues(forKeys: [.isExcludedFromBackupKey])
                    actual[name] = values.isExcludedFromBackup
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

// What the host's file system keeps, asked once a process: a CI runner's virtual Mac refuses to
// change a file's protection class (EINVAL) and keeps no backup flag, so the tests that read either
// run only where the host keeps it, as on a Mac a person uses and on a device.
private enum HostFileSystem {
    static let keepsProtectionClasses: Bool = {
        let file = FileManager.default.temporaryDirectory.appending(path: "ProtectionProbe-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        guard FileManager.default.createFile(atPath: file.path, contents: Data()) else { return false }
        return (try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUnlessOpen],
            ofItemAtPath: file.path
        )) != nil
    }()

    static let keepsBackupExclusion: Bool = {
        var file = FileManager.default.temporaryDirectory.appending(path: "BackupProbe-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        guard FileManager.default.createFile(atPath: file.path, contents: Data()) else { return false }
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        guard (try? file.setResourceValues(values)) != nil else { return false }
        let reread = URL(filePath: file.path)
        return (try? reread.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup == true
    }()
}
#endif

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

    @Test func storeFilesKeptAtAnotherClassAreProtectedUntilTheFirstUnlockWhenTheStoreOpens() async throws {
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

    @Test func theStoresFilesAreLeftOutOfBackups() async throws {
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
#endif

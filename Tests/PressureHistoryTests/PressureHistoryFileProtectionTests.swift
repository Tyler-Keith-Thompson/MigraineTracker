// The watch simulator keeps no Data Protection class (a file's attributes have no protection key),
// so the suite runs on the Mac and builds for watch devices, but not in the watch simulator. The
// watch keeps no pressure history; it uses only OncePerMinute from this module.
#if !(os(watchOS) && targetEnvironment(simulator))
import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import Testing

// The Data Protection class of the store's directory and files. macOS keeps and reports the class
// as iOS does, and gives new files Complete Until First User Authentication by default, so each
// test starts the directory, and any store file, at another class. The test keeps its store in a
// directory of its own under the temporary directory, removed in a `defer` however the test ends,
// then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryFileProtectionTests {
    @Test func theStoresDirectoryAndFilesAreProtectedUntilTheFirstUnlock() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected: [String: FileProtectionType] = [
            ".": .completeUntilFirstUserAuthentication,
            "PressureHistory.store": .completeUntilFirstUserAuthentication,
            "PressureHistory.store-shm": .completeUntilFirstUserAuthentication,
            "PressureHistory.store-wal": .completeUntilFirstUserAuthentication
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
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()

                for name in [".", "PressureHistory.store", "PressureHistory.store-shm", "PressureHistory.store-wal"] {
                    let attributes = try FileManager.default.attributesOfItem(atPath: directory.appending(path: name).path)
                    actual[name] = attributes[.protectionKey] as? FileProtectionType
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func storeFilesKeptAtAnotherClassAreProtectedUntilTheFirstUnlockWhenTheStoreOpens() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected: [String: FileProtectionType] = [
            "PressureHistory.store": .completeUntilFirstUserAuthentication,
            "PressureHistory.store-shm": .completeUntilFirstUserAuthentication,
            "PressureHistory.store-wal": .completeUntilFirstUserAuthentication
        ]
        var actual: [String: FileProtectionType] = [:]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }
            for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                try FileManager.default.setAttributes(
                    [.protectionKey: FileProtectionType.completeUnlessOpen],
                    ofItemAtPath: directory.appending(path: name).path
                )
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                _ = try await Container.pressureHistoryFileStore(url).readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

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
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected: [String: Bool] = [
            "PressureHistory.store": true,
            "PressureHistory.store-shm": true,
            "PressureHistory.store-wal": true
        ]
        var actual: [String: Bool] = [:]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()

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

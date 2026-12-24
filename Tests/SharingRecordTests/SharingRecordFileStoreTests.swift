import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import Synchronization
import Testing
@testable import SharingRecord

// The store in a file, under the data key a mocked data key store gives; the crypto is real. Each
// test keeps its file in a directory of its own under the temporary directory, removed in a `defer`
// however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct SharingRecordFileStoreTests {
    @Test func itemsRecordedAreReadBackByTheStoreOpenedAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Nested/SharingRecord.store")
        let key = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(key)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let now = Date()
        let first = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-60), json: Data(#"""
            {
                "event": "$screen"
            }
            """#.utf8))
        let second = SharedItem(destination: .axiom, kind: .logLine, sentAt: now, json: Data(#"{"level":"error"}"#.utf8))
        let expected = [second, first]
        var actual: [SharedItem]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.sharingRecordFileStore(url).record([first, second]).execute()
            }

            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actual = try await Container.sharingRecordFileStore(url).items().execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Sealed: neither the JSON sent nor where it went is in the clear on the disk.
    @Test func theFileHoldsNoItemInTheClear() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let marker = "MARKER-7f3a"
        let item = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: Date(), json: Data(#"{"event":"\#(marker)"}"#.utf8))
        var file = Data()
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.sharingRecordFileStore(url).record([item]).execute()
            }

            file = try Data(contentsOf: url)
        }

        #expect(!file.isEmpty)
        #expect(file.firstRange(of: Data(marker.utf8)) == nil)
        #expect(file.firstRange(of: Data("postHog".utf8)) == nil)
        #expect(file.firstRange(of: Data("usageEvent".utf8)) == nil)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The key stays on this device, so a backup restored to another would hold items nothing opens.
    @Test func theFileIsLeftOutOfBackups() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let item = SharedItem(destination: .axiom, kind: .logLine, sentAt: Date(), json: Data("{}".utf8))
        var actual: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.sharingRecordFileStore(url).record([item]).execute()
            }

            actual = try URL(filePath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }

        #expect(actual == true)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The record is the app's own, so it makes a key only when the creation gate lets the app's own
    // records make one.
    @Test func theFirstItemMakesTheKeyAsTheAppsOwnRecords() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .makeDataKey(for: .value(.background)).willReturn(DataKey())
        let item = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: Date(), json: Data("{}".utf8))
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }

                try await Container.sharingRecordFileStore(url).record([item]).execute()
            }
        }

        verify(dataKeys).makeDataKey(for: .value(.background)).called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Another store made the key between this one's read and its making: the store reads the key made.
    @Test func aKeyAnotherStoreMadeFirstIsTheOneUsed() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let key = DataKey()
        let reads = Mutex(0)
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willProduce { () throws(DataKeyError) in
                let read = reads.withLock { count in
                    count += 1
                    return count
                }
                guard read > 1 else { throw .missing }
                return key
            }
            .makeDataKey(for: .any).willThrow(DataKeyError.alreadyExists)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let item = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: Date(), json: Data("{}".utf8))
        let expected = [item]
        var actual: [SharedItem]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.sharingRecordFileStore(url).record([item]).execute()
            }

            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actual = try await Container.sharingRecordFileStore(url).items().execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func readingRecordingNothingAndDeletingARecordThatHoldsNothingMakeNoKeyAndNoFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(DataKeyError.missing)
        let expected: [SharedItem] = []
        var actual: [SharedItem]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.sharingRecordFileStore(url)

                actual = try await sut.items().execute()
                try await sut.record([]).execute()
                try await sut.removeAll().execute()
            }
        }

        #expect(actual == expected)
        verify(dataKeys).makeDataKey(for: .any).called(.never)
        verify(dataKeys).dataKey().called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // While another device's key may still come, the app's own records make none: the item waits in
    // memory, is read back with the rest, and the next record writes it once a key can be had.
    @Test func anItemRecordedWhileTheKeyCantBeHadWaitsAndIsWrittenNextTime() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let key = DataKey()
        let available = Mutex(false)
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willProduce { () throws(DataKeyError) in
                guard available.withLock({ $0 }) else { throw .missing }
                return key
            }
            .makeDataKey(for: .any).willThrow(DataKeyError.awaitingSharedKey)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let now = Date()
        let waiting = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-60), json: Data(#"{"event":"a"}"#.utf8))
        let later = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now, json: Data(#"{"event":"b"}"#.utf8))
        let expectedError = SharingRecordError.dataKeyUnavailable
        let expectedWaiting = [waiting]
        let expected = [later, waiting]
        var actualError: (any Error)?
        var actualWaiting: [SharedItem]?
        var actual: [SharedItem]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.sharingRecordFileStore(url)
                do {
                    try await sut.record([waiting]).execute()
                } catch {
                    actualError = error
                }
                actualWaiting = try await sut.items().execute()
                available.withLock { $0 = true }

                try await sut.record([later]).execute()
            }

            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actual = try await Container.sharingRecordFileStore(url).items().execute()
            }
        }

        #expect(actualError as? SharingRecordError == expectedError)
        #expect(actualWaiting == expectedWaiting)
        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func anItemRecordedAgainWhileItWaitsIsKeptOnce() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let key = DataKey()
        let available = Mutex(false)
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willProduce { () throws(DataKeyError) in
                guard available.withLock({ $0 }) else { throw .missing }
                return key
            }
            .makeDataKey(for: .any).willThrow(DataKeyError.awaitingSharedKey)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let now = Date()
        let waiting = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-60), json: Data(#"{"event":"a"}"#.utf8))
        let later = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now, json: Data(#"{"event":"b"}"#.utf8))
        let expectedWaiting = [waiting]
        let expected = [later, waiting]
        var actualWaiting: [SharedItem]?
        var actual: [SharedItem]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.sharingRecordFileStore(url)
                try? await sut.record([waiting]).execute()
                try? await sut.record([waiting]).execute()
                actualWaiting = try await sut.items().execute()
                available.withLock { $0 = true }

                try await sut.record([waiting, later]).execute()
                try await sut.record([waiting]).execute()
            }

            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actual = try await Container.sharingRecordFileStore(url).items().execute()
            }
        }

        #expect(actualWaiting == expectedWaiting)
        #expect(actual == expected)
    }

    @Test func aLockedKeychainFailsTheReadAndLosesNothing() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let key = DataKey()
        let locked = Mutex(false)
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(key)
            .dataKey(identifiedBy: .value(key.identifier)).willProduce { _ throws(DataKeyError) in
                guard !locked.withLock({ $0 }) else { throw .locked }
                return key
            }
        let item = SharedItem(destination: .axiom, kind: .logLine, sentAt: Date(), json: Data("{}".utf8))
        let expectedError = SharingRecordError.dataKeyUnavailable
        let expected = [item]
        var actualError: (any Error)?
        var actual: [SharedItem]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.sharingRecordFileStore(url).record([item]).execute()
            }
            locked.withLock { $0 = true }
            await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    _ = try await Container.sharingRecordFileStore(url).items().execute()
                } catch {
                    actualError = error
                }
            }
            locked.withLock { $0 = false }

            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actual = try await Container.sharingRecordFileStore(url).items().execute()
            }
        }

        #expect(actualError as? SharingRecordError == expectedError)
        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // An item under a key no longer held opens nowhere again, so it is passed over, and the next
    // write leaves it out.
    @Test func anItemUnderAKeyNoLongerHeldIsPassedOver() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let lost = DataKey()
        let current = DataKey()
        let lostKeys = MockDataKeyStore()
        given(lostKeys).dataKey().willReturn(lost)
        let currentKeys = MockDataKeyStore()
        given(currentKeys)
            .dataKey().willReturn(current)
            .dataKey(identifiedBy: .value(lost.identifier)).willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .value(current.identifier)).willReturn(current)
        let now = Date()
        let sealedUnderLost = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: now.addingTimeInterval(-60), json: Data("{}".utf8))
        let sealedUnderCurrent = SharedItem(destination: .axiom, kind: .logLine, sentAt: now, json: Data("{}".utf8))
        let expected = [sealedUnderCurrent]
        var actual: [SharedItem]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { lostKeys }
                try await Container.sharingRecordFileStore(url).record([sealedUnderLost]).execute()
            }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { currentKeys }
                try await Container.sharingRecordFileStore(url).record([sealedUnderCurrent]).execute()
            }

            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { currentKeys }
                actual = try await Container.sharingRecordFileStore(url).items().execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func deletingRemovesTheFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let item = SharedItem(destination: .axiom, kind: .logLine, sentAt: Date(), json: Data("{}".utf8))
        let expected: [SharedItem] = []
        var actual: [SharedItem]?
        var fileRemains: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.sharingRecordFileStore(url)
                try await sut.record([item]).execute()

                try await sut.removeAll().execute()

                fileRemains = FileManager.default.fileExists(atPath: url.path)
                actual = try await sut.items().execute()
            }
        }

        #expect(fileRemains == false)
        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Each item sealed in the same length, so a file of the same items is the same size: the old item
    // leaves the file, not just what is read from it.
    @Test func anItemSentMoreThan30DaysAgoIsLeftOutOfTheFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let withOld = directory.appending(path: "WithOld.store")
        let recentOnly = directory.appending(path: "RecentOnly.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let now = Date()
        let old = SharedItem(destination: .axiom, kind: .logLine, sentAt: now.addingTimeInterval(-31 * 24 * 60 * 60), json: Data("{}".utf8))
        let recent = SharedItem(destination: .axiom, kind: .logLine, sentAt: now, json: Data("{}".utf8))
        var expected: Int?
        var actual: Int?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.sharingRecordFileStore(recentOnly).record([recent]).execute()
                try await Container.sharingRecordFileStore(withOld).record([old, recent]).execute()
            }

            expected = try Data(contentsOf: recentOnly).count
            actual = try Data(contentsOf: withOld).count
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func deletingForgetsAnItemWaitingForTheKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willThrow(DataKeyError.awaitingSharedKey)
        let waiting = SharedItem(destination: .postHog, kind: .usageEvent, sentAt: Date(), json: Data(#"{"event":"a"}"#.utf8))
        let expected: [SharedItem] = []
        var actual: [SharedItem]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.sharingRecordFileStore(url)
                _ = try? await sut.record([waiting]).execute()

                try await sut.removeAll().execute()

                actual = try await sut.items().execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aFileThatDoesntHoldARecordThrowsCannotRead() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected = SharingRecordError.cannotRead
        var actual: (any Error)?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("not a record".utf8).write(to: url)
            await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    _ = try await Container.sharingRecordFileStore(url).items().execute()
                } catch {
                    actual = error
                }
            }
        }

        #expect(actual as? SharingRecordError == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A file where the record's directory should be: nothing can be written there, and the item
    // stays in memory.
    @Test func aRecordThatCantBeWrittenThrowsCannotSaveAndKeepsTheItem() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let blocker = directory.appending(path: "Blocker")
        let url = blocker.appending(path: "SharingRecord.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let item = SharedItem(destination: .axiom, kind: .logLine, sentAt: Date(), json: Data("{}".utf8))
        let expectedError = SharingRecordError.cannotSave
        let expected = [item]
        var actualError: (any Error)?
        var actual: [SharedItem]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data().write(to: blocker)
            try await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.sharingRecordFileStore(url)
                do {
                    try await sut.record([item]).execute()
                } catch {
                    actualError = error
                }

                actual = try await sut.items().execute()
            }
        }

        #expect(actualError as? SharingRecordError == expectedError)
        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aFileThatCantBeRemovedThrowsCannotSave() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SharingRecordTests-\(UUID().uuidString)")
        let url = directory.appending(path: "SharingRecord.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected = SharingRecordError.cannotSave
        var actual: (any Error)?
        do {
            defer {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
                try? FileManager.default.removeItem(at: directory)
            }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data().write(to: url)
            // A directory the file can't be unlinked from.
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
            await withTestContainer {
                Container.sharingRecordFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    try await Container.sharingRecordFileStore(url).removeAll().execute()
                } catch {
                    actual = error
                }
            }
        }

        #expect(actual as? SharingRecordError == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

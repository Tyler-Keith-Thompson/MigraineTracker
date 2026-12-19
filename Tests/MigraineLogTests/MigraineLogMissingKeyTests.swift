import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import MigraineLog
import Mockable
import SwiftData
import Testing

// Records sealed under a key this device doesn't hold (MT-36): the log says so, leaves them as they
// are until the person starts over, and then removes them, leaving no tombstone, and opens under a key
// of its own. The crypto is real; only the data key store, which reaches the Keychain, is a mock. Each
// test keeps its store in a directory of its own under the temporary directory, removed in a `defer`
// however the test ends, then checked gone. The rows are read with this version's model
// (SealedStoreVersion.swift), as someone with the store's file could.
@Suite(.timeLimit(.minutes(1)))
struct MigraineLogMissingKeyTests {
    @Test func aLogWithSealedEntriesAndNoKeyHeldHoldsRecordsUnderMissingKeys() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
        let expected = true
        var actual: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                actual = try await sut.holdsRecordsUnderMissingKeys().execute()
            }
        }

        #expect(actual == expected)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aLogWhoseRecordsAreAllUnderAKeyHeldHoldsNoneUnderMissingKeys() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let key = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willReturn(key)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let expected = false
        var actual: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)
                try await sut.append(entry).execute()

                actual = try await sut.holdsRecordsUnderMissingKeys().execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func anEmptyLogHoldsNoneUnderMissingKeysAndMakesNoKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(DataKeyError.missing)
        let expected = false
        var actual: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.migraineLogFileStore(url)

                actual = try await sut.holdsRecordsUnderMissingKeys().execute()
            }
        }

        #expect(actual == expected)
        verify(dataKeys).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func untilTheRecordsAreRemovedTheLogKeepsEverySealedRecordAsItWas() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let removed = MigraineEntry(start: Date(timeIntervalSince1970: 7_200), kind: .headache)
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willReturn(DataKey())
        struct Row: Hashable {
            let hour: Int
            let keyIdentifier: Data
            let sealed: Data
            let syncName: String
            let synced: Bool
        }
        func rows() throws -> Set<Row> {
            let container = try ModelContainer(
                for: SealedVersion.SealedMigraineEntry.self,
                configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
            )
            return Set(try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).map {
                Row(hour: $0.hour, keyIdentifier: $0.keyIdentifier, sealed: $0.sealed, syncName: $0.syncName, synced: $0.synced)
            })
        }
        let expectedEntries = [kept]
        var expected: Set<Row> = []
        var actual: Set<Row> = []
        var actualEntries: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            // An entry and a tombstone.
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                let store = Container.migraineLogFileStore(url)
                try await store.append(kept).execute()
                try await store.append(removed).execute()
                try await store.remove(removed).execute()
            }
            expected = try rows()

            // Every call the screens and the sync make, each failing or answering, and none of them
            // removing or changing a record.
            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                _ = try? await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                _ = try? await sut.append(MigraineEntry(start: Date(timeIntervalSince1970: 3))).execute()
                _ = try? await sut.remove(kept).execute()
                _ = try? await sut.updateTriggers(of: kept, to: Triggers([.stress])).execute()
                _ = try? await sut.unsyncedRecords(limit: 400).execute()
                _ = try? await sut.markAllUnsynced().execute()
                _ = try? await sut.holdsRecordsUnderMissingKeys().execute()
            }
            actual = try rows()

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                actualEntries = try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        // The key that sealed them still opens them.
        #expect(actualEntries == expectedEntries)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func removingRecordsUnderMissingKeysLeavesNoneUnderTheOldKeyAndNewEntriesKeptUnderANewOneReadBack() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let old = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let removed = MigraineEntry(start: Date(timeIntervalSince1970: 7_200), kind: .headache)
        let new = MigraineEntry(start: Date(timeIntervalSince1970: 1_800_000_000))
        let oldKey = DataKey()
        let newKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(oldKey)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
            .makeDataKey(for: .value(.personLogged)).willReturn(newKey)
        let relaunched = MockDataKeyStore()
        given(relaunched)
            .dataKey().willReturn(newKey)
            .dataKey(identifiedBy: .value(newKey.identifier)).willReturn(newKey)
        let expectedKeys = [newKey.identifier]
        let expectedEntries = [new]
        var actualKeys: [Data] = []
        var actualEntries: [MigraineEntry] = []
        var actualAfterRelaunch: [MigraineEntry] = []
        var actualUnsynced = 0
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                let store = Container.migraineLogFileStore(url)
                try await store.append(old).execute()
                try await store.append(removed).execute()
                try await store.remove(removed).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                // As the screen finds it first: a log it can't open.
                _ = try? await sut.append(new).execute()

                try await sut.removeRecordsUnderMissingKeys().execute()
                try await sut.append(new).execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                // What goes to the person's other devices: the new entry alone, no tombstone.
                actualUnsynced = try await sut.unsyncedRecords(limit: 400).execute().count
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                actualKeys = try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedMigraineEntry>()).map(\.keyIdentifier)
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { relaunched }
                actualAfterRelaunch = try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actualKeys == expectedKeys)
        #expect(actualEntries == expectedEntries)
        #expect(actualAfterRelaunch == expectedEntries)
        #expect(actualUnsynced == 1)
        verify(reader).makeDataKey(for: .value(.personLogged)).called(.once)
        verify(reader).makeDataKey(for: .value(.background)).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func removingRecordsUnderMissingKeysKeepsThoseUnderAKeyHeldAndMakesNoKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let lost = MigraineEntry(start: Date(timeIntervalSince1970: 7_200))
        let heldKey = DataKey()
        let lostKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(heldKey)
        let otherWriter = MockDataKeyStore()
        given(otherWriter)
            .dataKey().willReturn(lostKey)
            .dataKey(identifiedBy: .value(heldKey.identifier)).willReturn(heldKey)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willReturn(heldKey)
            .dataKey(identifiedBy: .value(heldKey.identifier)).willReturn(heldKey)
            .dataKey(identifiedBy: .value(lostKey.identifier)).willThrow(DataKeyError.missing)
        let expectedBefore = true
        let expectedAfter = false
        let expectedEntries = [kept]
        var actualBefore: Bool?
        var actualAfter: Bool?
        var actualEntries: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(kept).execute()
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { otherWriter }
                try await Container.migraineLogFileStore(url).append(lost).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                actualBefore = try await sut.holdsRecordsUnderMissingKeys().execute()

                try await sut.removeRecordsUnderMissingKeys().execute()

                actualAfter = try await sut.holdsRecordsUnderMissingKeys().execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualBefore == expectedBefore)
        #expect(actualAfter == expectedAfter)
        #expect(actualEntries == expectedEntries)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aKeySharedSinceAMissingKeyWasFoundOpensTheLogOnceTheCheckFindsItHeld() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let key = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(key)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey().willReturn(key)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let expectedError = MigraineLogError.missingDataKey
        let expectedHolds = false
        let expectedEntries = [entry]
        var actualError: MigraineLogError?
        var actualHolds: Bool?
        var actualEntries: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                do {
                    _ = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                } catch {
                    actualError = error as? MigraineLogError
                }

                actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualHolds == expectedHolds)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test(arguments: [
        (DataKeyError.locked, MigraineLogError.dataKeyUnavailable),
        (.failure, .dataKeyUnavailable),
        (.cannotUnwrap, .cannotUnwrapDataKey)
    ])
    func keysThatCannotBeReadRemoveNothing(failure: DataKeyError, expectedError: MigraineLogError) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(failure)
            .makeDataKey(for: .any).willReturn(DataKey())
        let expectedRows = 1
        var actualError: MigraineLogError?
        var actualRows: Int?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                do {
                    try await sut.removeRecordsUnderMissingKeys().execute()
                } catch {
                    actualError = error as? MigraineLogError
                }
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.SealedMigraineEntry.self,
                    configurations: ModelConfiguration("MigraineLog", url: url, cloudKitDatabase: .none)
                )
                actualRows = try ModelContext(container).fetchCount(FetchDescriptor<SealedVersion.SealedMigraineEntry>())
            }
        }

        #expect(actualError == expectedError)
        #expect(actualRows == expectedRows)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test(arguments: [DataKeyError.locked, .failure, .cannotUnwrap])
    func aKeyThatCannotBeMadeFailsTheRemovalAndATryOnceItCanStartsOver(failure: DataKeyError) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let old = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let new = MigraineEntry(start: Date(timeIntervalSince1970: 1_800_000_000))
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willThrow(failure)
            .makeDataKey(for: .any).willReturn(DataKey())
        let expectedError: MigraineLogError = failure == .cannotUnwrap ? .cannotUnwrapDataKey : .dataKeyUnavailable
        let expectedEntries = [new]
        var actualError: MigraineLogError?
        var actualEntries: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(old).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                do {
                    try await sut.removeRecordsUnderMissingKeys().execute()
                } catch {
                    actualError = error as? MigraineLogError
                }

                try await sut.removeRecordsUnderMissingKeys().execute()
                try await sut.append(new).execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualEntries == expectedEntries)
        verify(reader).makeDataKey(for: .any).called(2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func theLogInMemoryHoldsNoneUnderMissingKeysAndRemovesNone() async throws {
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let expectedHolds = false
        let expectedEntries = [entry]
        var actualHolds: Bool?
        var actualEntries: [MigraineEntry] = []
        try await withTestContainer {
            Container.migraineLogStore.useProduction()
            let sut = Container.migraineLogStore()
            try await sut.append(entry).execute()

            actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
            try await sut.removeRecordsUnderMissingKeys().execute()
            actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
        }

        #expect(actualHolds == expectedHolds)
        #expect(actualEntries == expectedEntries)
    }

    @Test func aCheckThatFindsRecordsUnderAMissingKeyLeavesTheFailureRememberedAndAsksTheKeychainNoMore() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
        let expectedErrors: [MigraineLogError?] = [.missingDataKey, .missingDataKey]
        let expectedHolds = true
        var actualErrors: [MigraineLogError?] = []
        var actualHolds: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                do {
                    _ = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    actualErrors.append(nil)
                } catch {
                    actualErrors.append(error as? MigraineLogError)
                }
                actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
                do {
                    _ = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    actualErrors.append(nil)
                } catch {
                    actualErrors.append(error as? MigraineLogError)
                }
            }
        }

        #expect(actualErrors == expectedErrors)
        #expect(actualHolds == expectedHolds)
        // The second read answers from the failure the first remembered.
        verify(reader).dataKey().called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aCheckThatFindsEveryKeyHeldLeavesAFailureOfAnotherKindRemembered() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let key = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(key)
        // The current key can't be unwrapped, though the one that sealed the records can.
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.cannotUnwrap)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let expectedErrors: [MigraineLogError?] = [.cannotUnwrapDataKey, .cannotUnwrapDataKey]
        let expectedHolds = false
        var actualErrors: [MigraineLogError?] = []
        var actualHolds: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                do {
                    _ = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    actualErrors.append(nil)
                } catch {
                    actualErrors.append(error as? MigraineLogError)
                }
                actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
                do {
                    _ = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    actualErrors.append(nil)
                } catch {
                    actualErrors.append(error as? MigraineLogError)
                }
            }
        }

        #expect(actualErrors == expectedErrors)
        #expect(actualHolds == expectedHolds)
        verify(reader).dataKey().called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aKeySharedSinceAWrongKeyWasFoundOpensTheStoreOnceTheCheckFindsItHeld() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let entry = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let oldKey = DataKey()
        let ownKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(oldKey)
        // This device holds a key of its own, then another device shares the one that sealed the records.
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willReturn(ownKey)
            .dataKey(identifiedBy: .value(ownKey.identifier)).willReturn(ownKey)
            .dataKey(identifiedBy: .value(oldKey.identifier)).willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .value(oldKey.identifier)).willReturn(oldKey)
        let expectedError = MigraineLogError.wrongDataKey
        let expectedHolds = false
        let expectedEntries = [entry]
        var actualError: MigraineLogError?
        var actualHolds: Bool?
        var actualEntries: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(entry).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                do {
                    _ = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                } catch {
                    actualError = error as? MigraineLogError
                }

                actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualHolds == expectedHolds)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aKeyAnotherStoreMadeFirstIsReadAndTheLogOpensUnderIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let old = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let new = MigraineEntry(start: Date(timeIntervalSince1970: 1_800_000_000))
        let existingKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        // The history made the key between this store's read and its own try, as both start over together.
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey().willReturn(existingKey)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
            .makeDataKey(for: .value(.personLogged)).willThrow(DataKeyError.alreadyExists)
        // The device in a later launch, holding only the key the other store made.
        let relaunched = MockDataKeyStore()
        given(relaunched)
            .dataKey().willReturn(existingKey)
            .dataKey(identifiedBy: .value(existingKey.identifier)).willReturn(existingKey)
        let expectedEntries = [new]
        var actualEntries: [MigraineEntry] = []
        var actualAfterRelaunch: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(old).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                try await sut.removeRecordsUnderMissingKeys().execute()
                try await sut.append(new).execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { relaunched }
                actualAfterRelaunch = try await Container.migraineLogFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actualEntries == expectedEntries)
        #expect(actualAfterRelaunch == expectedEntries)
        verify(reader).makeDataKey(for: .any).called(.once)
        verify(reader).dataKey().called(2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aLogOpenedAlreadyFindsAndRemovesTheRecordsUnderAMissingKeyAndKeepsTheRest() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "MigraineLogTests-\(UUID().uuidString)")
        let url = directory.appending(path: "MigraineLog.store")
        let kept = MigraineEntry(start: Date(timeIntervalSince1970: 1))
        let lost = MigraineEntry(start: Date(timeIntervalSince1970: 7_200))
        let heldKey = DataKey()
        let lostKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(heldKey)
        let otherWriter = MockDataKeyStore()
        given(otherWriter)
            .dataKey().willReturn(lostKey)
            .dataKey(identifiedBy: .value(heldKey.identifier)).willReturn(heldKey)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willReturn(heldKey)
            .dataKey(identifiedBy: .value(heldKey.identifier)).willReturn(heldKey)
            .dataKey(identifiedBy: .value(lostKey.identifier)).willThrow(DataKeyError.missing)
        let expectedOpened = [kept]
        let expectedBefore = true
        let expectedAfter = false
        let expectedEntries = [kept]
        var actualOpened: [MigraineEntry] = []
        var actualBefore: Bool?
        var actualAfter: Bool?
        var actualEntries: [MigraineEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.migraineLogFileStore(url).append(kept).execute()
            }
            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { otherWriter }
                try await Container.migraineLogFileStore(url).append(lost).execute()
            }

            try await withTestContainer {
                Container.migraineLogFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.migraineLogFileStore(url)
                // A read of the first hour alone opens the store, by its earliest entry, under the key held.
                actualOpened = try await sut.entries(in: DateInterval(start: Date(timeIntervalSince1970: 0), duration: 3_600)).execute()
                actualBefore = try await sut.holdsRecordsUnderMissingKeys().execute()

                try await sut.removeRecordsUnderMissingKeys().execute()

                actualAfter = try await sut.holdsRecordsUnderMissingKeys().execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualOpened == expectedOpened)
        #expect(actualBefore == expectedBefore)
        #expect(actualAfter == expectedAfter)
        #expect(actualEntries == expectedEntries)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

import Afluent
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Hunches
import MigraineLog
import Mockable
import Synchronization
import Testing

// The store in a file, under the data key a mocked data key store gives; the crypto is real. Each
// test keeps its file in a directory of its own under the temporary directory, removed in a `defer`
// however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct HunchFileStoreTests {
    @Test func hunchesKeptAreReadBackByTheStoreOpenedAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Nested/Hunches.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let kept = try Hunch(kinds: .only(PainKind.other(name: PainName("Jaw pain")).category), conditions: [
            HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002.4),
            HunchCondition(series: .temperature, measure: .twentyFourHourChange, direction: .atOrBelow, threshold: 11.1)
        ])
        let removed = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expected = [kept]
        var actual: [Hunch]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(url)
                try await sut.keep(kept).execute()
                try await sut.keep(removed).execute()
                try await sut.remove(removed.id).execute()
            }

            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actual = try await Container.hunchFileStore(url).hunches().execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Two stores over one file would each write what it read, over what the other kept.
    @Test func everyResolutionWithOneURLIsTheOneStore() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Hunches.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let hunches = try (0 ..< 3).map { index in
            try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 830 + Double(index))])
        }
        let expected = hunches
        var actual: [Hunch]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let first = Container.hunchFileStore(url)
                try await first.keep(hunches[0]).execute()
                try await Container.hunchFileStore(url).keep(hunches[1]).execute()
                try await first.keep(hunches[2]).execute()
            }

            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actual = try await Container.hunchFileStore(url).hunches().execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The key stays on this device, so a backup restored to another would hold hunches nothing opens.
    @Test func theFileIsLeftOutOfBackups() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Hunches.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        var actual: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.hunchFileStore(url).keep(hunch).execute()
            }

            actual = try URL(filePath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        }

        #expect(actual == true)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Another store made the key between this one's read and its making: the store reads the key made.
    @Test func aKeyAnotherStoreMadeFirstIsTheOneUsed() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Hunches.store")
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
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expected = [key.identifier]
        var actual: [Data] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(url)

                try await sut.keep(hunch).execute()

                actual = try await sut.unsyncedRecords(limit: 10).execute().map(\.keyIdentifier)
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func theFirstHunchMakesTheKeyAsThePersonsOwn() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Hunches.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .makeDataKey(for: .value(.personLogged)).willReturn(DataKey())
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(url)

                try await sut.keep(hunch).execute()
            }
        }

        verify(dataKeys).makeDataKey(for: .value(.personLogged)).called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func everyCallButKeepingOnAnEmptyStoreWithNoKeyAnswersAsEmptyAndMakesNone() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Hunches.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(DataKeyError.missing)
        let expectedHunches: [Hunch] = []
        let expectedRecords: [HunchRecord] = []
        let expectedError = HunchStoreError.hunchNotFound
        var actualHunches: [Hunch]?
        var actualRecords: [HunchRecord]?
        var actualError: (any Error)?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(url)

                actualHunches = try await sut.hunches().execute()
                actualRecords = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markSynced([]).execute()
                try await sut.markAllUnsynced().execute()
                try await sut.receive([]).execute()
                do {
                    try await sut.remove(UUID()).execute()
                } catch {
                    actualError = error
                }
            }
        }

        #expect(actualHunches == expectedHunches)
        #expect(actualRecords == expectedRecords)
        #expect(actualError as? HunchStoreError == expectedError)
        verify(dataKeys).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aFileThatIsntAStoresThrowsCannotOpenStore() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Hunches.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected = HunchStoreError.cannotOpenStore
        var actual: (any Error)?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("not a store".utf8).write(to: url)
            await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(url)
                do {
                    _ = try await sut.hunches().execute()
                } catch {
                    actual = error
                }
            }
        }

        #expect(actual as? HunchStoreError == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aFileThatCantBeWrittenThrowsCannotSaveAndKeepsWhatItHeld() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        // A file stands where the store's directory goes, so the store can't be written.
        let blocker = directory.appending(path: "Blocker")
        let url = blocker.appending(path: "Hunches.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expectedError = HunchStoreError.cannotSave
        let expectedHunches: [Hunch] = []
        var actualError: (any Error)?
        var actualHunches: [Hunch]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data().write(to: blocker)
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.hunchFileStore(url)
                do {
                    try await sut.keep(hunch).execute()
                } catch {
                    actualError = error
                }
                actualHunches = try await sut.hunches().execute()
            }
        }

        #expect(actualError as? HunchStoreError == expectedError)
        #expect(actualHunches == expectedHunches)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreWithHunchesAndNoKeyHeldHoldsRecordsUnderMissingKeysAndThrowsMissingDataKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Hunches.store")
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expectedHolds = true
        let expectedError = HunchStoreError.missingDataKey
        var actualHolds: Bool?
        var actualError: (any Error)?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.hunchFileStore(url).keep(hunch).execute()
            }

            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.hunchFileStore(url)
                actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
                do {
                    _ = try await sut.hunches().execute()
                } catch {
                    actualError = error
                }
            }
        }

        #expect(actualHolds == expectedHolds)
        #expect(actualError as? HunchStoreError == expectedError)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aHunchUnderAnotherKeyThrowsWrongDataKeyUntilThatKeyIsShared() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Hunches.store")
        let earlier = DataKey()
        let current = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(earlier)
        // Whether another device has shared the earlier key yet, which the test sets.
        let shared = Mutex(false)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willReturn(current)
            .dataKey(identifiedBy: .value(current.identifier)).willReturn(current)
            .dataKey(identifiedBy: .value(earlier.identifier)).willProduce { _ throws(DataKeyError) in
                guard shared.withLock({ $0 }) else { throw .missing }
                return earlier
            }
        let hunch = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let expectedError = HunchStoreError.wrongDataKey
        let expectedHunches = [hunch]
        var actualError: (any Error)?
        var actualHolds: [Bool] = []
        var actualHunches: [Hunch]?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.hunchFileStore(url).keep(hunch).execute()
            }

            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.hunchFileStore(url)
                do {
                    _ = try await sut.hunches().execute()
                } catch {
                    actualError = error
                }
                actualHolds.append(try await sut.holdsRecordsUnderMissingKeys().execute())
                // Another device shares the earlier key.
                shared.withLock { $0 = true }
                actualHolds.append(try await sut.holdsRecordsUnderMissingKeys().execute())

                actualHunches = try await sut.hunches().execute()
            }
        }

        #expect(actualError as? HunchStoreError == expectedError)
        #expect(actualHolds == [true, false])
        #expect(actualHunches == expectedHunches)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func removingRecordsUnderMissingKeysKeepsTheRestAndOpensUnderANewKeyAtOnce() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "HunchesTests-\(UUID().uuidString)")
        let url = directory.appending(path: "Hunches.store")
        let lostKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(lostKey)
        let made = DataKey()
        // The key made when the person starts over, which the store then reads as the one held.
        let held = Mutex<DataKey?>(nil)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willProduce { () throws(DataKeyError) in
                guard let key = held.withLock({ $0 }) else { throw .missing }
                return key
            }
            .dataKey(identifiedBy: .value(lostKey.identifier)).willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .value(made.identifier)).willReturn(made)
            .makeDataKey(for: .value(.personLogged)).willProduce { _ in
                held.withLock { $0 = made }
                return made
            }
        let lost = try Hunch(conditions: [HunchCondition(series: .barometer, measure: .level, direction: .atOrBelow, threshold: 833)])
        let new = try Hunch(conditions: [HunchCondition(series: .weatherPressure, measure: .level, direction: .atOrBelow, threshold: 1_002)])
        let expectedHolds = false
        let expectedHunches = [new]
        let expectedUnsynced = 1
        var actualHolds: Bool?
        var actualHunches: [Hunch]?
        var actualUnsynced = 0
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.hunchFileStore(url).keep(lost).execute()
            }

            try await withTestContainer {
                Container.hunchFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.hunchFileStore(url)
                try await sut.removeRecordsUnderMissingKeys().execute()
                try await sut.keep(new).execute()
                actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
                actualHunches = try await sut.hunches().execute()
                actualUnsynced = try await sut.unsyncedRecords(limit: 10).execute().count
            }
        }

        #expect(actualHolds == expectedHolds)
        #expect(actualHunches == expectedHunches)
        #expect(actualUnsynced == expectedUnsynced)
        verify(reader).makeDataKey(for: .value(.personLogged)).called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

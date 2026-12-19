import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// Records sealed under a key this device doesn't hold (MT-36): the store says so, leaves them as they
// are until the person starts over, and then removes them and opens under a key of its own. The crypto
// is real; only the data key store, which reaches the Keychain, is a mock. Each test keeps its store in
// a directory of its own under the temporary directory, removed in a `defer` however the test ends,
// then checked gone. The rows are read with this version's models (PlaintextStoreVersions.swift), as
// someone with the store's file could.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryMissingKeyTests {
    @Test func aStoreWithSealedReadingsAndNoKeyHeldHoldsRecordsUnderMissingKeys() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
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
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                actual = try await sut.holdsRecordsUnderMissingKeys().execute()
            }
        }

        #expect(actual == expected)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreWhoseRecordsAreAllUnderAKeyHeldHoldsNoneUnderMissingKeys() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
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
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([reading]).execute()

                actual = try await sut.holdsRecordsUnderMissingKeys().execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func anEmptyStoreHoldsNoneUnderMissingKeysAndMakesNoKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(DataKeyError.missing)
        let expected = false
        var actual: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)

                actual = try await sut.holdsRecordsUnderMissingKeys().execute()
            }
        }

        #expect(actual == expected)
        verify(dataKeys).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func untilTheRecordsAreRemovedTheStoreKeepsEverySealedRecordAsItWas() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = [
            PressureReading(pressure: Measurement(value: 101.0, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 1), source: .barometer),
            PressureReading(pressure: Measurement(value: 101.2, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 7_200), source: .weather)
        ]
        let writerKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(writerKey)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willReturn(DataKey())
        struct Row: Hashable {
            let kind: String
            let hour: Int
            let keyIdentifier: Data
            let sealed: Data
            let syncName: String
            let synced: Bool
        }
        func rows() throws -> Set<Row> {
            let container = try ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )
            let context = ModelContext(container)
            let readings = try context.fetch(FetchDescriptor<SealedVersion.SealedPressureReading>()).map {
                Row(kind: "reading", hour: $0.hour, keyIdentifier: $0.keyIdentifier, sealed: $0.sealed, syncName: $0.syncName, synced: $0.synced)
            }
            let summaries = try context.fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).map {
                Row(kind: "summary", hour: $0.hour, keyIdentifier: $0.keyIdentifier, sealed: $0.sealed, syncName: $0.syncName, synced: $0.synced)
            }
            return Set(readings + summaries)
        }
        var expected: Set<Row> = []
        var actual: Set<Row> = []
        var actualReadings: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append(readings).execute()
            }
            // A summary beside the readings, as one more than 90 days old would be kept.
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                context.insert(
                    SealedVersion.SealedHourlyPressure(hour: 4, keyIdentifier: writerKey.identifier, sealed: Data(repeating: 7, count: 48))
                )
                try context.save()
            }
            expected = try rows()

            // Every call the screens and the sync make, each failing or answering, and none of them
            // removing or changing a record.
            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                let everything = DateInterval(start: .distantPast, end: .distantFuture)
                _ = try? await sut.readings(in: everything).execute()
                _ = try? await sut.entries(in: everything).execute()
                _ = try? await sut.append(readings).execute()
                _ = try? await sut.compact(now: Date(timeIntervalSince1970: 100_000_000)).execute()
                _ = try? await sut.unsyncedRecords(limit: 400).execute()
                _ = try? await sut.markAllUnsynced().execute()
                _ = try? await sut.holdsRecordsUnderMissingKeys().execute()
            }
            actual = try rows()

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                actualReadings = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: Date(timeIntervalSince1970: 10_000)))
                    .execute()
            }
        }

        #expect(actual == expected)
        // The key that sealed them still opens them.
        #expect(actualReadings == readings)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func removingRecordsUnderMissingKeysLeavesNoneUnderTheOldKeyAndNewReadingsKeptUnderANewOneReadBack() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let oldReadings = [
            PressureReading(pressure: Measurement(value: 101.0, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 1), source: .barometer),
            PressureReading(pressure: Measurement(value: 101.2, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 7_200), source: .weather)
        ]
        let newReading = PressureReading(
            pressure: Measurement(value: 100.4, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_800_000_000),
            source: .barometer
        )
        let oldKey = DataKey()
        let newKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(oldKey)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
            .makeDataKey(for: .value(.personLogged)).willReturn(newKey)
        // The device after starting over, in a later launch: it holds the new key.
        let relaunched = MockDataKeyStore()
        given(relaunched)
            .dataKey().willReturn(newKey)
            .dataKey(identifiedBy: .value(newKey.identifier)).willReturn(newKey)
        let expectedKeys = [newKey.identifier]
        let expectedReadings = [newReading]
        var actualKeys: [Data] = []
        var actualReadings: [PressureReading] = []
        var actualAfterRelaunch: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append(oldReadings).execute()
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                context.insert(SealedVersion.SealedHourlyPressure(hour: 4, keyIdentifier: oldKey.identifier, sealed: Data(repeating: 7, count: 48)))
                try context.save()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                // As the screen finds it first: a store it can't open.
                _ = try? await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                try await sut.removeRecordsUnderMissingKeys().execute()
                try await sut.append([newReading]).execute()
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                actualKeys = try context.fetch(FetchDescriptor<SealedVersion.SealedPressureReading>()).map(\.keyIdentifier)
                    + context.fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).map(\.keyIdentifier)
            }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { relaunched }
                actualAfterRelaunch = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actualKeys == expectedKeys)
        #expect(actualReadings == expectedReadings)
        #expect(actualAfterRelaunch == expectedReadings)
        // As for an entry the person logs: made at once, even while key sharing holds the gate.
        verify(reader).makeDataKey(for: .value(.personLogged)).called(.once)
        verify(reader).makeDataKey(for: .value(.background)).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func removingRecordsUnderMissingKeysKeepsThoseUnderAKeyHeldAndMakesNoKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let kept = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let lost = PressureReading(
            pressure: Measurement(value: 101.2, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_200),
            source: .weather
        )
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
        let expectedReadings = [kept]
        var actualBefore: Bool?
        var actualAfter: Bool?
        var actualReadings: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([kept]).execute()
            }
            // A later reading under a key this device never held: the store opens, by its earliest
            // record, and a read that reaches the later one fails.
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { otherWriter }
                try await Container.pressureHistoryFileStore(url).append([lost]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                actualBefore = try await sut.holdsRecordsUnderMissingKeys().execute()

                try await sut.removeRecordsUnderMissingKeys().execute()

                actualAfter = try await sut.holdsRecordsUnderMissingKeys().execute()
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualBefore == expectedBefore)
        #expect(actualAfter == expectedAfter)
        #expect(actualReadings == expectedReadings)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aKeySharedSinceAMissingKeyWasFoundOpensTheStoreOnceTheCheckFindsItHeld() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let key = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(key)
        // None held at first; then another device shares the key that sealed the history.
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey().willReturn(key)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let expectedError = PressureHistoryError.missingDataKey
        let expectedHolds = false
        let expectedReadings = [reading]
        var actualError: PressureHistoryError?
        var actualHolds: Bool?
        var actualReadings: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                do {
                    _ = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                } catch {
                    actualError = error as? PressureHistoryError
                }

                actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualHolds == expectedHolds)
        #expect(actualReadings == expectedReadings)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test(arguments: [
        (DataKeyError.locked, PressureHistoryError.dataKeyUnavailable),
        (.failure, .dataKeyUnavailable),
        (.cannotUnwrap, .cannotUnwrapDataKey)
    ])
    func keysThatCannotBeReadRemoveNothing(failure: DataKeyError, expectedError: PressureHistoryError) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(failure)
            .makeDataKey(for: .any).willReturn(DataKey())
        let expectedRows = 1
        var actualError: PressureHistoryError?
        var actualRows: Int?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }

            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                do {
                    try await sut.removeRecordsUnderMissingKeys().execute()
                } catch {
                    actualError = error as? PressureHistoryError
                }
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                actualRows = try ModelContext(container).fetchCount(FetchDescriptor<SealedVersion.SealedPressureReading>())
            }
        }

        #expect(actualError == expectedError)
        #expect(actualRows == expectedRows)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test(arguments: [DataKeyError.locked, .failure, .cannotUnwrap])
    func aKeyThatCannotBeMadeFailsTheRemovalAndATryOnceItCanStartsOver(failure: DataKeyError) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let oldReading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let newReading = PressureReading(
            pressure: Measurement(value: 100.4, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_800_000_000),
            source: .barometer
        )
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willThrow(failure)
            .makeDataKey(for: .any).willReturn(DataKey())
        let expectedError: PressureHistoryError = failure == .cannotUnwrap ? .cannotUnwrapDataKey : .dataKeyUnavailable
        let expectedReadings = [newReading]
        var actualError: PressureHistoryError?
        var actualReadings: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([oldReading]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                do {
                    try await sut.removeRecordsUnderMissingKeys().execute()
                } catch {
                    actualError = error as? PressureHistoryError
                }

                try await sut.removeRecordsUnderMissingKeys().execute()
                try await sut.append([newReading]).execute()
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualReadings == expectedReadings)
        verify(reader).makeDataKey(for: .any).called(2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func removingFromAnEmptyStoreMakesAKeyForThePersonAndNewReadingsReadBack() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .makeDataKey(for: .value(.personLogged)).willReturn(DataKey())
        let expected = [reading]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)

                try await sut.removeRecordsUnderMissingKeys().execute()
                try await sut.append([reading]).execute()
                actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        verify(dataKeys).makeDataKey(for: .any).called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func theStoreInMemoryHoldsNoneUnderMissingKeysAndRemovesNone() async throws {
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let expectedHolds = false
        let expectedReadings = [reading]
        var actualHolds: Bool?
        var actualReadings: [PressureReading] = []
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()

            actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
            try await sut.removeRecordsUnderMissingKeys().execute()
            actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
        }

        #expect(actualHolds == expectedHolds)
        #expect(actualReadings == expectedReadings)
    }

    @Test func aCheckThatFindsRecordsUnderAMissingKeyLeavesTheFailureRememberedAndAsksTheKeychainNoMore() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
        let expectedErrors: [PressureHistoryError?] = [.missingDataKey, .missingDataKey]
        let expectedHolds = true
        var actualErrors: [PressureHistoryError?] = []
        var actualHolds: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                do {
                    _ = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    actualErrors.append(nil)
                } catch {
                    actualErrors.append(error as? PressureHistoryError)
                }
                actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
                do {
                    _ = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    actualErrors.append(nil)
                } catch {
                    actualErrors.append(error as? PressureHistoryError)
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
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let key = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(key)
        // The current key can't be unwrapped, though the one that sealed the records can.
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.cannotUnwrap)
            .dataKey(identifiedBy: .value(key.identifier)).willReturn(key)
        let expectedErrors: [PressureHistoryError?] = [.cannotUnwrapDataKey, .cannotUnwrapDataKey]
        let expectedHolds = false
        var actualErrors: [PressureHistoryError?] = []
        var actualHolds: Bool?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                do {
                    _ = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    actualErrors.append(nil)
                } catch {
                    actualErrors.append(error as? PressureHistoryError)
                }
                actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
                do {
                    _ = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    actualErrors.append(nil)
                } catch {
                    actualErrors.append(error as? PressureHistoryError)
                }
            }
        }

        #expect(actualErrors == expectedErrors)
        #expect(actualHolds == expectedHolds)
        verify(reader).dataKey().called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aKeySharedSinceAWrongKeyWasFoundOpensTheStoreOnceTheCheckFindsItHeld() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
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
        let expectedError = PressureHistoryError.wrongDataKey
        let expectedHolds = false
        let expectedReadings = [reading]
        var actualError: PressureHistoryError?
        var actualHolds: Bool?
        var actualReadings: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                do {
                    _ = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                } catch {
                    actualError = error as? PressureHistoryError
                }

                actualHolds = try await sut.holdsRecordsUnderMissingKeys().execute()
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualHolds == expectedHolds)
        #expect(actualReadings == expectedReadings)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aSummaryAloneUnderAMissingKeyIsFoundAndRemovedAndTheReadingsUnderTheKeyHeldStay() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let heldKey = DataKey()
        let lostKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(heldKey)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willReturn(heldKey)
            .dataKey(identifiedBy: .value(heldKey.identifier)).willReturn(heldKey)
            .dataKey(identifiedBy: .value(lostKey.identifier)).willThrow(DataKeyError.missing)
        func summaryKeys() throws -> [Data] {
            let container = try ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )
            return try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).map(\.keyIdentifier)
        }
        let expectedHoldsBefore = true
        let expectedHoldsAfter = false
        let expectedSummaryKeys: [Data] = []
        let expectedReadings = [reading]
        var actualHoldsBefore: Bool?
        var actualHoldsAfter: Bool?
        var actualSummaryKeys: [Data] = []
        var actualReadings: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }
            // A summary from a device whose key this one never held, beside readings it can open.
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                context.insert(
                    SealedVersion.SealedHourlyPressure(hour: 4, keyIdentifier: lostKey.identifier, sealed: Data(repeating: 7, count: 48))
                )
                try context.save()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                actualHoldsBefore = try await sut.holdsRecordsUnderMissingKeys().execute()
                try await sut.removeRecordsUnderMissingKeys().execute()
                actualHoldsAfter = try await sut.holdsRecordsUnderMissingKeys().execute()
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: Date(timeIntervalSince1970: 10_000))).execute()
            }
            actualSummaryKeys = try summaryKeys()
        }

        #expect(actualHoldsBefore == expectedHoldsBefore)
        #expect(actualHoldsAfter == expectedHoldsAfter)
        #expect(actualSummaryKeys == expectedSummaryKeys)
        #expect(actualReadings == expectedReadings)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aKeyAnotherStoreMadeFirstIsReadAndTheHistoryOpensUnderIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let oldReading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let newReading = PressureReading(
            pressure: Measurement(value: 100.4, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_800_000_000),
            source: .barometer
        )
        let existingKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        // The log made the key between this store's read and its own try, as both start over together.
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
        let expectedReadings = [newReading]
        var actualReadings: [PressureReading] = []
        var actualAfterRelaunch: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([oldReading]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.removeRecordsUnderMissingKeys().execute()
                try await sut.append([newReading]).execute()
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { relaunched }
                actualAfterRelaunch = try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualAfterRelaunch == expectedReadings)
        verify(reader).makeDataKey(for: .any).called(.once)
        verify(reader).dataKey().called(2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aHistoryOpenedAlreadyFindsAndRemovesTheRecordsUnderAMissingKeyAndKeepsTheRest() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let kept = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let lost = PressureReading(
            pressure: Measurement(value: 101.2, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_200),
            source: .weather
        )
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
        let expectedReadings = [kept]
        var actualOpened: [PressureReading] = []
        var actualBefore: Bool?
        var actualAfter: Bool?
        var actualReadings: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([kept]).execute()
            }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { otherWriter }
                try await Container.pressureHistoryFileStore(url).append([lost]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                // A read of the first hour alone opens the store, by its earliest record, under the key held.
                actualOpened = try await sut.readings(in: DateInterval(start: Date(timeIntervalSince1970: 0), duration: 3_600)).execute()
                actualBefore = try await sut.holdsRecordsUnderMissingKeys().execute()

                try await sut.removeRecordsUnderMissingKeys().execute()

                actualAfter = try await sut.holdsRecordsUnderMissingKeys().execute()
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualOpened == expectedOpened)
        #expect(actualBefore == expectedBefore)
        #expect(actualAfter == expectedAfter)
        #expect(actualReadings == expectedReadings)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

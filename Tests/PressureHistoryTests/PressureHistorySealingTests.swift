import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// What the file store keeps on disk, and what it does with the data key it is given. The crypto is
// real; only the data key store, which reaches the Keychain, is a mock. Each test keeps its store
// in a directory of its own under the temporary directory, removed in a `defer` however the test
// ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistorySealingTests {
    @Test func noFileOfTheStoreHoldsAReadingsPressureTimeOrLocationInTheClear() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let kilopascals = 101.987
        let latitude = 47.61
        let longitude = -122.33
        let timestamp = Date(timeIntervalSince1970: 1_765_432_123.5)
        let reading = PressureReading(
            pressure: Measurement(value: kilopascals, unit: .kilopascals),
            timestamp: timestamp,
            source: .barometer,
            location: Coordinate(latitude: latitude, longitude: longitude)
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        // Each value as SQLite or a text encoding would write it: the double's bytes in either
        // order, and its decimal digits.
        func encodings(of value: Double) -> [Data] {
            [
                withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) },
                withUnsafeBytes(of: value.bitPattern.littleEndian) { Data($0) },
                Data(String(value).utf8)
            ]
        }
        let values = [kilopascals, latitude, longitude, timestamp.timeIntervalSinceReferenceDate, timestamp.timeIntervalSince1970]
        // What makes finding nothing mean something: the scan reads the store's files, and the
        // store holds the reading.
        let expectedFiles = ["PressureHistory.store", "PressureHistory.store-shm", "PressureHistory.store-wal"]
        let expectedReadings = [reading]
        let expected: [Data] = []
        var actualFiles: [String] = []
        var actualReadings: [PressureReading] = []
        var actual: [Data] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([reading]).execute()
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

                // Read while the store is open, so its write-ahead log and shared memory are there too.
                let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                actualFiles = files.map(\.lastPathComponent).sorted()
                let bytes = try files.map { try Data(contentsOf: $0) }
                actual = values.flatMap(encodings).filter { needle in bytes.contains { $0.range(of: needle) != nil } }
            }
        }

        #expect(actualFiles == expectedFiles)
        #expect(actualReadings == expectedReadings)
        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreReopenedUnderAnotherKeyThrowsWrongDataKeyFromReadingsAndAppend() async throws {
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
        given(reader).dataKey().willReturn(DataKey())
            .dataKey(identifiedBy: .any).willThrow(.missing)
        let expected: [PressureHistoryError?] = [.wrongDataKey, .wrongDataKey]
        var actual: [PressureHistoryError?] = []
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
                    _ = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                } catch {
                    actual.append(error as? PressureHistoryError)
                }
                do {
                    try await sut.append([reading]).execute()
                } catch {
                    actual.append(error as? PressureHistoryError)
                }
            }
        }

        #expect(actual == expected)
        // The second call throws what the first found without asking for the key again.
        verify(reader).dataKey().called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreWithSealedReadingsAndNoKeptKeyThrowsMissingDataKeyAndMakesNoNewKey() async throws {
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
            .makeDataKey(for: .any).willReturn(DataKey())
        let expected: [PressureHistoryError?] = [.missingDataKey, .missingDataKey]
        var actual: [PressureHistoryError?] = []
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
                    _ = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                } catch {
                    actual.append(error as? PressureHistoryError)
                }
                do {
                    try await sut.append([reading]).execute()
                } catch {
                    actual.append(error as? PressureHistoryError)
                }
            }
        }

        #expect(actual == expected)
        // The second call throws what the first found without asking for the key again.
        verify(reader).dataKey().called(.once)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aNewStoreWithNoKeptKeyMakesOneOnceAndSealsUnderIt() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let made = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willReturn(made)
        let reader = MockDataKeyStore()
        given(reader).dataKey().willReturn(made)
        let expected = [reading]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([reading]).execute()
                try await sut.append([]).execute()
            }

            // Opened under the key made, the readings come back.
            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                return try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        verify(dataKeys).makeDataKey(for: .value(.background)).called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test(arguments: [DataKeyError.locked, .failure, .alreadyExists])
    func aDataKeyThatCannotBeReadThrowsDataKeyUnavailableAndIsAskedForAgain(_ failure: DataKeyError) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(failure)
        let expected: [PressureHistoryError?] = [.dataKeyUnavailable, .dataKeyUnavailable]
        var actual: [PressureHistoryError?] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                for _ in 0 ..< 2 {
                    do {
                        _ = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    } catch {
                        actual.append(error as? PressureHistoryError)
                    }
                }
            }
        }

        #expect(actual == expected)
        verify(dataKeys).dataKey().called(2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aKeptKeyThatDoesNotUnwrapThrowsCannotUnwrapDataKeyWithoutAskingAgain() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(DataKeyError.cannotUnwrap)
        let expected: [PressureHistoryError?] = [.cannotUnwrapDataKey, .cannotUnwrapDataKey]
        var actual: [PressureHistoryError?] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                for _ in 0 ..< 2 {
                    do {
                        _ = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    } catch {
                        actual.append(error as? PressureHistoryError)
                    }
                }
            }
        }

        #expect(actual == expected)
        verify(dataKeys).dataKey().called(.once)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aDeviceKeyThatDoesNotUnwrapWhenMakingAKeyThrowsCannotUnwrapDataKey() async throws {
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
            .makeDataKey(for: .any).willThrow(DataKeyError.cannotUnwrap)
        let expected = PressureHistoryError.cannotUnwrapDataKey
        var actual: PressureHistoryError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    try await Container.pressureHistoryFileStore(url).append([reading]).execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test(arguments: [DataKeyError.locked, .failure, .alreadyExists])
    func aDataKeyThatCannotBeMadeThrowsDataKeyUnavailable(_ failure: DataKeyError) async throws {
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
            .makeDataKey(for: .any).willThrow(failure)
        let expected = PressureHistoryError.dataKeyUnavailable
        var actual: PressureHistoryError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    try await Container.pressureHistoryFileStore(url).append([reading]).execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // On the first launch the pressure history and the migraine log can both find no key and both
    // make one; the Keychain keeps the first, so the other reads that one and seals under it.
    @Test func aKeyTheOtherStoreMadeMeanwhileIsReadAgainAndSealedUnder() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let kept = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys)
            .dataKey().willThrow(DataKeyError.missing)
            .dataKey().willReturn(kept)
            .makeDataKey(for: .any).willThrow(DataKeyError.alreadyExists)
        let reader = MockDataKeyStore()
        given(reader).dataKey().willReturn(kept)
        let expected = [reading]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }

            // Opened under the key the other store made, the reading comes back.
            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                return try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        verify(dataKeys).makeDataKey(for: .any).called(.once)
        verify(dataKeys).dataKey().called(2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aKeyTheOtherStoreMadeMeanwhileThatDoesNotUnwrapThrowsCannotUnwrapDataKey() async throws {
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
            .dataKey().willThrow(DataKeyError.cannotUnwrap)
            .makeDataKey(for: .any).willThrow(DataKeyError.alreadyExists)
        let expected = PressureHistoryError.cannotUnwrapDataKey
        var actual: PressureHistoryError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    try await Container.pressureHistoryFileStore(url).append([reading]).execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCouldNotGetItsKeyOpensOnTheNextCallOnceItCan() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        // Locked before the first unlock, then unlocked.
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willThrow(DataKeyError.locked).dataKey().willReturn(DataKey())
        let expectedError = PressureHistoryError.dataKeyUnavailable
        let expectedReadings = [reading]
        var actualError: PressureHistoryError?
        var actualReadings: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }

                let sut = Container.pressureHistoryFileStore(url)
                do {
                    try await sut.append([reading]).execute()
                } catch {
                    actualError = error as? PressureHistoryError
                }
                try await sut.append([reading]).execute()
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualReadings == expectedReadings)
        // Asked once by the call that failed and once by the one that opened the store; the third
        // call goes through the store already open.
        verify(dataKeys).dataKey().called(2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aSealedReadingChangedInTheFileIsLeftOutAndTheRestComeBack() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let damaged = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let intact = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 18_001),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected = [intact]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([damaged, intact]).execute()
            }
            // One bit of the first reading's ciphertext flipped, with this version's model
            // (PlaintextStoreVersions.swift).
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let descriptor = FetchDescriptor<SealedVersion.SealedPressureReading>(predicate: #Predicate { $0.hour == 0 })
                let stored = try #require(try context.fetch(descriptor).first)
                var sealed = stored.sealed
                sealed[sealed.startIndex + 20] ^= 0x01
                stored.sealed = sealed
                try context.save()
            }

            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aSealedReadingMovedToAnotherHourInTheFileIsLeftOutAndTheRestComeBack() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let moved = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let intact = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 18_001),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected = [intact]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([moved, intact]).execute()
            }
            // The first reading filed an hour later, with this version's model
            // (PlaintextStoreVersions.swift).
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let descriptor = FetchDescriptor<SealedVersion.SealedPressureReading>(predicate: #Predicate { $0.hour == 0 })
                let stored = try #require(try context.fetch(descriptor).first)
                stored.hour += 1
                try context.save()
            }

            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Unheld, or held but answered with another key than it names, as a keyring that went wrong
    // might: the record's own check finds that one.
    @Test(arguments: [false, true])
    func aReadingSealedUnderAnotherKeyAmongTheStoresThrowsWrongDataKey(keyringAnswersAnotherKey: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = [
            PressureReading(pressure: Measurement(value: 101.0, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 1), source: .barometer),
            PressureReading(
                pressure: Measurement(value: 101.1, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 18_001),
                source: .barometer
            )
        ]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        if keyringAnswersAnotherKey {
            given(dataKeys).dataKey(identifiedBy: .any).willReturn(DataKey())
        } else {
            given(dataKeys).dataKey(identifiedBy: .any).willThrow(.missing)
        }
        let expected = PressureHistoryError.wrongDataKey
        var actual: PressureHistoryError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append(readings).execute()
            }
            // The later reading's key identifier made another key's, with this version's model
            // (PlaintextStoreVersions.swift): the store's check when it opens reads the first
            // reading kept, and the query reads both.
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let descriptor = FetchDescriptor<SealedVersion.SealedPressureReading>(predicate: #Predicate { $0.hour == 5 })
                let later = try #require(try context.fetch(descriptor).first)
                later.keyIdentifier = DataKey().identifier
                try context.save()
            }

            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    _ = try await Container.pressureHistoryFileStore(url)
                        .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                        .execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func readingsWithAndWithoutALocationSealToTheSameLength() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = [
            PressureReading(
                pressure: Measurement(value: 101.987, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer,
                location: Coordinate(latitude: 47.61, longitude: -122.33)
            ),
            PressureReading(pressure: Measurement(value: 99.5, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 2), source: .barometer)
        ]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        // The nonce, the 210-byte plaintext and the tag.
        let expected = [238, 238]
        var actual: [Int] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append(readings).execute()
            }
            // Read with this version's model (PlaintextStoreVersions.swift).
            let container = try ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )
            actual = try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedPressureReading>()).map(\.sealed.count)
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aReadingIsSealedBoundToTheLabelsLengthTheLabelAndTheHour() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_200),
            source: .barometer
        )
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let label = Data("SealedPressureReading".utf8)
        let hour = withUnsafeBytes(of: Int64(2).bigEndian) { Data($0) }
        // With the label's length first, and without it, as the label and hour alone would be.
        let candidates = [Data([UInt8(label.count)]) + label + hour, label + hour]
        let expected = [true, false]
        var actual: [Bool] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }
            // Read with this version's model (PlaintextStoreVersions.swift).
            let container = try ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )
            let stored = try #require(try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedPressureReading>()).first)
            actual = candidates.map { authenticatedData in (try? dataKey.open(stored.sealed, authenticating: authenticatedData)) != nil }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

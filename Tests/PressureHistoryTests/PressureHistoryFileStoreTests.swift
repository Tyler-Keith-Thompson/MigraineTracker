import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import Testing

// Each test keeps its store in a directory of its own under the temporary directory, removes it
// in a `defer` however the test ends, then checks that it is gone.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryFileStoreTests {
    @Test func readingsAppendedOutOfOrderComeBackOldestFirstAfterTheStoreIsReopened() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = [
            PressureReading(
                pressure: Measurement(value: 101.2, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_700_000_300),
                source: .barometer
            ),
            PressureReading(
                pressure: Measurement(value: 100.8, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_700_000_100),
                source: .barometer
            ),
            PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_700_000_200),
                source: .barometer
            )
        ]
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [readings[1], readings[2], readings[0]]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append(readings).execute()
            }

            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                return try await sut.readings(in: interval).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aReopenedStoreKeepsEveryAppendAndAddsToThem() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let first = PressureReading(
            pressure: Measurement(value: 100.9, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let second = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 2),
            source: .barometer
        )
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [first, second]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([first]).execute()
            }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([second]).execute()
            }

            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                return try await sut.readings(in: interval).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func storesInDifferentFilesKeepTheirOwnReadings() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected: [PressureReading] = []
        var actual: [PressureReading] = [reading]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(directory.appending(path: "One.store")).append([reading]).execute()

                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Two.store"))
                actual = try await sut.readings(in: interval).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aSecondResolutionForTheSameFileSeesTheReadingsAppended() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [reading]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()

                let sut = Container.pressureHistoryFileStore(url)
                actual = try await sut.readings(in: interval).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeOpenedThrowsCannotOpenStoreFromAppend() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        // A store under a plain file, which can't hold a directory: SwiftData can't create it.
        let blocker = directory.appending(path: "NotADirectory")
        let url = blocker.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let expected = PressureHistoryError.cannotOpenStore
        var actual: PressureHistoryError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("not a directory".utf8).write(to: blocker)
            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }

                let sut = Container.pressureHistoryFileStore(url)
                do {
                    try await sut.append([reading]).execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeOpenedThrowsCannotOpenStoreFromReadings() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        // A store under a plain file, which can't hold a directory: SwiftData can't create it.
        let blocker = directory.appending(path: "NotADirectory")
        let url = blocker.appending(path: "PressureHistory.store")
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = PressureHistoryError.cannotOpenStore
        var actual: PressureHistoryError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("not a directory".utf8).write(to: blocker)
            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }

                let sut = Container.pressureHistoryFileStore(url)
                do {
                    _ = try await sut.readings(in: interval).execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeWrittenThrowsCannotSaveAndKeepsNoneOfTheReadings() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let kept = PressureReading(
            pressure: Measurement(value: 100.9, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let refused = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 2),
            source: .barometer
        )
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedError = PressureHistoryError.cannotSave
        let expectedReadings = [kept]
        var actualError: PressureHistoryError?
        var actualReadings: [PressureReading] = []
        do {
            defer {
                // Writable again, or the directory's files couldn't be removed.
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
                try? FileManager.default.removeItem(at: directory)
            }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([kept]).execute()
            }
            // Read-only files in a read-only directory: SwiftData reopens the store read-only.
            for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: directory.appending(path: name).path)
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }

                let sut = Container.pressureHistoryFileStore(url)
                do {
                    try await sut.append([refused]).execute()
                } catch {
                    actualError = error as? PressureHistoryError
                }
                actualReadings = try await sut.readings(in: interval).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualReadings == expectedReadings)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeReadThrowsCannotFetch() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = PressureHistoryError.cannotFetch
        var actual: PressureHistoryError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([reading]).execute()
                // The open store's files overwritten with bytes that aren't SQLite: its next read
                // finds no database.
                for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                    let file = try FileHandle(forWritingTo: directory.appending(path: name))
                    try file.write(contentsOf: Data(repeating: 0x41, count: 8_192))
                    try file.close()
                }

                do {
                    _ = try await sut.readings(in: interval).execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeWrittenThrowsCannotSaveFromCompactAndKeepsItsReadings() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        // Two in one minute, so compacting would remove the second.
        let readings = [
            PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_340_000),
                source: .barometer
            ),
            PressureReading(
                pressure: Measurement(value: 101.1, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_340_001),
                source: .barometer
            )
        ]
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedError = PressureHistoryError.cannotSave
        let expectedReadings = readings
        var actualError: PressureHistoryError?
        var actualReadings: [PressureReading] = []
        do {
            defer {
                // Writable again, or the directory's files couldn't be removed.
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
                try? FileManager.default.removeItem(at: directory)
            }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append(readings).execute()
            }
            // Read-only files in a read-only directory: SwiftData reopens the store read-only.
            for name in try FileManager.default.contentsOfDirectory(atPath: directory.path) {
                try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: directory.appending(path: name).path)
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }

                let sut = Container.pressureHistoryFileStore(url)
                do {
                    _ = try await sut.compact(now: now).execute()
                } catch {
                    actualError = error as? PressureHistoryError
                }
                actualReadings = try await sut.readings(in: interval).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualReadings == expectedReadings)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

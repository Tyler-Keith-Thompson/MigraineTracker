import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import Testing

// Removing every record: from the default store, kept in memory, and from the file store, whose
// failures need a file. The file tests keep their store in a directory of their own under the
// temporary directory, removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryRemoveAllTests {
    // The barometer's readings of an hour more than 90 days before `now` are summed up by the
    // compaction, so the store holds a reading of each source and a summary before the removal.
    @Test func removingAllLeavesNoReadingAndNoSummary() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 101.2, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_780_000_000),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101.0, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_340_000),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101.4, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1_797_340_000),
                    source: .weather
                )
            ]
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedBefore = 3
            let expected: [PressureHistoryEntry] = []

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            _ = try await sut.compact(now: now).execute()
            let actualBefore = try await sut.entries(in: interval).execute()
            try await sut.removeAll().execute()
            let actual = try await sut.entries(in: interval).execute()

            #expect(actualBefore.count == expectedBefore)
            #expect(actualBefore.contains { if case .hourly = $0 { true } else { false } })
            #expect(actual == expected)
        }
    }

    @Test func removingAllFromAnEmptyStoreLeavesItEmpty() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [PressureReading] = []

            let sut = Container.pressureHistoryStore()
            try await sut.removeAll().execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func readingsAppendedAfterRemovingAllAreKept() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let removed = PressureReading(
                pressure: Measurement(value: 101.2, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 60),
                source: .barometer
            )
            let kept = PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 120),
                source: .weather
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [kept]

            let sut = Container.pressureHistoryStore()
            try await sut.append([removed]).execute()
            try await sut.removeAll().execute()
            try await sut.append([kept]).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aRemovalIsKeptWhenTheFileStoreIsReopened() async throws {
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
        let expected: [PressureReading] = []
        var actual: [PressureReading] = [reading]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([reading]).execute()
                try await sut.removeAll().execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                actual = try await Container.pressureHistoryFileStore(url).readings(in: interval).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeOpenedThrowsCannotOpenStoreFromRemoveAll() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        // A store under a plain file, which can't hold a directory: SwiftData can't create it.
        let blocker = directory.appending(path: "NotADirectory")
        let url = blocker.appending(path: "PressureHistory.store")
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
                    try await sut.removeAll().execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeWrittenThrowsCannotSaveAndKeepsEveryReading() async throws {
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
        let expectedError = PressureHistoryError.cannotSave
        let expectedReadings = [reading]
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
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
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
                    try await sut.removeAll().execute()
                } catch {
                    actualError = error as? PressureHistoryError
                }
                // Read through the same store, whose context a removal left half done would show.
                actualReadings = try await sut.readings(in: interval).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualReadings == expectedReadings)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

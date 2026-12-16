import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// The location each reading carries, through the store and back. The in-memory store's tests write
// no files; the file store's keep theirs in a directory of their own under the temporary directory,
// removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryLocationTests {
    @Test func aReadingWithALocationComesBackWithIt() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 101.325, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_700_000_000),
                source: .barometer,
                location: Coordinate(latitude: 51.51, longitude: -0.13)
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: Coordinate? = Coordinate(latitude: 51.51, longitude: -0.13)

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let actual = try #require(try await sut.readings(in: interval).execute().first).location

            #expect(actual == expected)
        }
    }

    @Test func aReadingWithoutALocationComesBackWithout() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let reading = PressureReading(
                pressure: Measurement(value: 101.325, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_700_000_000),
                source: .barometer
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected: [Coordinate?] = [nil]

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading]).execute()
            let actual = try await sut.readings(in: interval).execute().map(\.location)

            #expect(actual == expected)
        }
    }

    @Test func readingsWithAndWithoutALocationEachKeepTheirOwn() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let readings = [
                PressureReading(
                    pressure: Measurement(value: 101.0, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 1),
                    source: .barometer,
                    location: Coordinate(latitude: -33.87, longitude: 151.21)
                ),
                PressureReading(
                    pressure: Measurement(value: 101.1, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 2),
                    source: .barometer
                ),
                PressureReading(
                    pressure: Measurement(value: 101.2, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 3),
                    source: .barometer,
                    location: Coordinate(latitude: 0, longitude: 0)
                )
            ]
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = readings

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func aReadingsLocationSurvivesReopeningTheFile() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = [
            PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer,
                location: Coordinate(latitude: 40.71, longitude: -74.01)
            ),
            PressureReading(
                pressure: Measurement(value: 101.1, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 2),
                source: .barometer
            )
        ]
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = readings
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

    @Test func aStoreWrittenBeforeReadingsHadALocationOpensWithItsReadingsAndTakesNewOnes() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let added = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 2),
            source: .barometer,
            location: Coordinate(latitude: 40.71, longitude: -74.01)
        )
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [
            PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer
            ),
            added
        ]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // The store as the first version wrote it, with that version's model
            // (PlaintextStoreVersions.swift beside this file).
            do {
                let configuration = ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                let container = try ModelContainer(for: FirstVersion.StoredPressureReading.self, configurations: configuration)
                let context = ModelContext(container)
                context.insert(FirstVersion.StoredPressureReading(kilopascals: 100.9, timestamp: Date(timeIntervalSince1970: 1), source: "barometer"))
                try context.save()
            }

            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([added]).execute()
                return try await sut.readings(in: interval).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// The ground's height a weather reading carries: kept sealed with it (layout 4), read back with it,
// and left out of readings sealed before the store kept it (layout 3, which ends after the ragweed
// pollen). Stores written by that version are made here record by record, each plaintext laid out
// and sealed by hand under a real data key, as that version sealed them; only the data key store,
// which reaches the Keychain, is a mock. Each file store is in a directory of its own under the
// temporary directory, removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryElevationTests {
    @Test func aReadingsHeightComesBackFromTheFileInMetersAndOneWithoutComesBackWithout() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_206_400),
                source: .weather,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                conditions: WeatherConditions(relativeHumidity: 21),
                elevation: Measurement(value: 1_597, unit: .meters)
            ),
            // Below the sea, as by the Dead Sea.
            PressureReading(
                pressure: Measurement(value: 1_060.2, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_210_000),
                source: .weather,
                location: Coordinate(latitude: 31.5, longitude: 35.5),
                elevation: Measurement(value: -430, unit: .meters)
            ),
            PressureReading(
                pressure: Measurement(value: 1_018.3, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_213_600),
                source: .weather
            )
        ]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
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
                return try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // 5,240 feet is 1,597.152 meters.
    @Test func aHeightInFeetComesBackInMeters() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 1_015.7, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .weather,
            elevation: Measurement(value: 5_240, unit: .feet)
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedMeters = 1_597.152
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }

            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.pressureHistoryFileStore(url)
                    .readings(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        let elevation = try #require(actual.first?.elevation)
        #expect(elevation.unit == .meters)
        #expect(abs(elevation.value - expectedMeters) < 1e-9)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A weather reading sealed as layout 3 laid it out, with a location, a condition and an air
    // quality value: it comes back with all three and no height.
    @Test func aStoreWrittenBeforeReadingsCarriedTheirHeightReadsBackEveryReadingWithNone() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        let timestamp = Date(timeIntervalSince1970: 1_797_206_400)
        let hour = Int(timestamp.timeIntervalSince1970 / 3_600)
        // Relative humidity is the second condition: 0b0100_0000. The US AQI is the fifth air
        // quality value: the fifth bit of the first byte, 0b0000_1000.
        let reading: Data = Data([3]) + bigEndian(101.57) + bigEndian(timestamp.timeIntervalSinceReferenceDate)
        let place: Data = Data([2, 1]) + bigEndian(39.74) + bigEndian(-104.99)
        let conditions: Data = Data([1, 0x40]) + bigEndian(0) + bigEndian(21) + Data(count: 48)
        let airQuality: Data = Data([1, 0x08, 0]) + Data(count: 32) + bigEndian(42) + Data(count: 48)
        let plaintext = reading + place + conditions + airQuality
        let label = Data("SealedPressureReading".utf8)
        let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(hour).bigEndian) { Data($0) }
        let expectedLength = 192
        let expected = [PressureReading(
            pressure: Measurement(value: 101.57, unit: .kilopascals),
            timestamp: timestamp,
            source: .weather,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            conditions: WeatherConditions(relativeHumidity: 21),
            airQuality: AirQuality(usAirQualityIndex: 42)
        )]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                context.insert(SealedVersion.SealedPressureReading(
                    hour: hour,
                    keyIdentifier: dataKey.identifier,
                    sealed: try dataKey.seal(plaintext, authenticating: authenticatedData)
                ))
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

        #expect(plaintext.count == expectedLength)
        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Plaintexts no version writes, each sealed properly beside an intact reading: layout 4's byte at
    // layout 3's length, layout 3's byte at layout 4's, and a "has elevation" flag other than 0 or 1.
    @Test(arguments: [
        (UInt8(4), 192, UInt8(0)),
        (UInt8(3), 201, UInt8(0)),
        (UInt8(4), 201, UInt8(2))
    ])
    func aReadingWhoseHeightIsLaidOutAsNoVersionWritesIsLeftOutAndTheRestComeBack(layout: UInt8, length: Int, flag: UInt8) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let intact = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 18_001),
            source: .weather,
            elevation: Measurement(value: 11, unit: .meters)
        )
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        // A weather reading of 101.0 kPa at 1970-01-01T00:00:01Z with no location, conditions or
        // air quality, then the elevation's flag and 100 m, cut to `length`.
        let reading: Data = Data([layout]) + bigEndian(101.0) + bigEndian(Date(timeIntervalSince1970: 1).timeIntervalSinceReferenceDate)
        let place: Data = Data([2, 0]) + bigEndian(0) + bigEndian(0)
        let conditions: Data = Data([0, 0]) + Data(count: 64)
        let airQuality: Data = Data([0, 0, 0]) + Data(count: 88)
        let elevation: Data = Data([flag]) + bigEndian(100)
        let plaintext = (reading + place + conditions + airQuality + elevation).prefix(length)
        let label = Data("SealedPressureReading".utf8)
        let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(0).bigEndian) { Data($0) }
        let expected = [intact]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([intact]).execute()
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                context.insert(SealedVersion.SealedPressureReading(
                    hour: 0,
                    keyIdentifier: dataKey.identifier,
                    sealed: try dataKey.seal(plaintext, authenticating: authenticatedData)
                ))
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

    // Two of the hour's weather readings alike but for the height, appended in either order: the one
    // with a height stays, and of two heights the lower.
    @Test(arguments: [false, true])
    func ofTwoWeatherReadingsAlikeButForTheirHeightCompactionKeepsTheSameOneWhateverTheOrder(reversed: Bool) async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_206_400)
            func reading(_ meters: Double?) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 21),
                    elevation: meters.map { Measurement(value: $0, unit: .meters) }
                )
            }
            let readings = [reading(nil), reading(1_600), reading(1_597)]
            Container.pressureHistoryStore.useProduction()
            let sut = Container.pressureHistoryStore()
            for each in reversed ? readings.reversed() : readings {
                try await sut.append([each]).execute()
            }
            let expected = [reading(1_597)]

            _ = try await sut.compact(now: hour.addingTimeInterval(86_400)).execute()

            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expected)
        }
    }
}

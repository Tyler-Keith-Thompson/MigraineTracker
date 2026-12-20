import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// The weather conditions a weather reading carries: kept sealed with it, read back with it, and
// left out of readings sealed before the store kept them (layout 1, which ends after the
// longitude). Stores written by that version are made here record by record, each plaintext laid
// out and sealed by hand under a real data key, as that version sealed them; only the data key
// store, which reaches the Keychain, is a mock. Each file store is in a directory of its own under
// the temporary directory, removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryWeatherConditionsTests {
    @Test func everyConditionOfAWeatherReadingAndEachOneItLacksComeBackFromTheFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_206_400),
                source: .weather,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                conditions: WeatherConditions(
                    temperature: Measurement(value: -0.5, unit: .celsius),
                    relativeHumidity: 21,
                    dewPoint: Measurement(value: -20.2, unit: .celsius),
                    apparentTemperature: Measurement(value: -4.8, unit: .celsius),
                    windSpeed: Measurement(value: 3.6, unit: .kilometersPerHour),
                    windGusts: Measurement(value: 38.9, unit: .kilometersPerHour),
                    precipitation: Measurement(value: 0.2, unit: .millimeters),
                    cloudCover: 5
                )
            ),
            PressureReading(
                pressure: Measurement(value: 1_017.2, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_210_000),
                source: .weather,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                conditions: WeatherConditions(
                    temperature: nil,
                    relativeHumidity: 33,
                    dewPoint: Measurement(value: -16.2, unit: .celsius),
                    apparentTemperature: nil,
                    windSpeed: Measurement(value: 6, unit: .kilometersPerHour),
                    windGusts: nil,
                    precipitation: Measurement(value: 0, unit: .millimeters),
                    cloudCover: nil
                )
            ),
            PressureReading(
                pressure: Measurement(value: 1_018.3, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_213_600),
                source: .weather,
                conditions: WeatherConditions()
            ),
            PressureReading(
                pressure: Measurement(value: 84, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_213_660),
                source: .barometer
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

    @Test func readingsFromEitherSourceWithOrWithoutConditionsSealToTheSameLength() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = [
            PressureReading(
                pressure: Measurement(value: 101.5, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 3_600),
                source: .weather,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                conditions: WeatherConditions(
                    temperature: Measurement(value: 12.3, unit: .celsius),
                    relativeHumidity: 40,
                    dewPoint: Measurement(value: -1.2, unit: .celsius),
                    apparentTemperature: Measurement(value: 10.1, unit: .celsius),
                    windSpeed: Measurement(value: 20, unit: .kilometersPerHour),
                    windGusts: Measurement(value: 41.4, unit: .kilometersPerHour),
                    precipitation: Measurement(value: 1.5, unit: .millimeters),
                    cloudCover: 100
                )
            ),
            PressureReading(
                pressure: Measurement(value: 101.4, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 7_200),
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 40)
            ),
            PressureReading(pressure: Measurement(value: 99.5, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 7_260), source: .barometer)
        ]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        // The nonce, the 210-byte plaintext and the tag.
        let expected = [238, 238, 238]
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

    // Two readings sealed as layout 1 laid them out: a barometer reading with a location, and a
    // weather reading without one.
    @Test func aStoreWrittenBeforeReadingsCarriedConditionsReadsBackEveryReadingWithNone() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        func sealedAsLayoutOne(
            kilopascals: Double,
            timestamp: Date,
            source: UInt8,
            location: Coordinate?
        ) throws -> SealedVersion.SealedPressureReading {
            let hour = Int((timestamp.timeIntervalSince1970 / 3_600).rounded(.down))
            let plaintext = Data([1]) + bigEndian(kilopascals) + bigEndian(timestamp.timeIntervalSinceReferenceDate)
                + Data([source, location == nil ? 0 : 1]) + bigEndian(location?.latitude ?? 0) + bigEndian(location?.longitude ?? 0)
            let label = Data("SealedPressureReading".utf8)
            let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(hour).bigEndian) { Data($0) }
            return SealedVersion.SealedPressureReading(
                hour: hour,
                keyIdentifier: dataKey.identifier,
                sealed: try dataKey.seal(plaintext, authenticating: authenticatedData)
            )
        }
        let expected = [
            PressureReading(
                pressure: Measurement(value: 84.25, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_206_430),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99)
            ),
            PressureReading(
                pressure: Measurement(value: 101.57, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_210_000),
                source: .weather
            )
        ]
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
                context.insert(try sealedAsLayoutOne(
                    kilopascals: 84.25,
                    timestamp: Date(timeIntervalSince1970: 1_797_206_430),
                    source: 1,
                    location: Coordinate(latitude: 39.74, longitude: -104.99)
                ))
                context.insert(try sealedAsLayoutOne(
                    kilopascals: 101.57,
                    timestamp: Date(timeIntervalSince1970: 1_797_210_000),
                    source: 2,
                    location: nil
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

    // Plaintexts no version writes, each sealed properly beside an intact reading: layout 1's byte
    // at layout 2's length, layout 2's byte at layout 1's, a layout no version has, a "has
    // conditions" flag other than 0 or 1, and a reading without conditions with one marked present.
    @Test(arguments: [
        (UInt8(1), 101, UInt8(0), UInt8(0)),
        (UInt8(2), 35, UInt8(0), UInt8(0)),
        (UInt8(9), 101, UInt8(0), UInt8(0)),
        (UInt8(2), 101, UInt8(2), UInt8(0)),
        (UInt8(2), 101, UInt8(0), UInt8(0x80))
    ])
    func aReadingLaidOutAsNoVersionWritesIsLeftOutAndTheRestComeBack(layout: UInt8, length: Int, flag: UInt8, present: UInt8) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let intact = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 18_001),
            source: .weather,
            conditions: WeatherConditions(cloudCover: 50)
        )
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        // A weather reading of 101.0 kPa at 1970-01-01T00:00:01Z with no location, then the
        // conditions' two flags and zeros, cut or padded to `length`.
        let laidOut = Data([layout]) + bigEndian(101.0) + bigEndian(Date(timeIntervalSince1970: 1).timeIntervalSinceReferenceDate)
            + Data([2, 0]) + bigEndian(0) + bigEndian(0) + Data([flag, present]) + Data(count: 64)
        let plaintext = laidOut.prefix(length)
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

    // The hour's weather reading kept before the store kept conditions, then the same hour asked
    // for again with them, at a higher pressure: compaction keeps the one with conditions.
    @Test func ofAnHoursWeatherReadingsCompactionKeepsTheOneWithConditionsWhateverItsPressure() async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_206_400)
            let withoutConditions = PressureReading(
                pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                location: Coordinate(latitude: 39.74, longitude: -104.99)
            )
            let withConditions = PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                conditions: WeatherConditions(temperature: Measurement(value: -0.5, unit: .celsius), relativeHumidity: 21)
            )
            Container.pressureHistoryStore.useProduction()
            let sut = Container.pressureHistoryStore()
            try await sut.append([withoutConditions]).execute()
            try await sut.append([withConditions]).execute()
            let expected = [withConditions]
            let expectedCompaction = PressureHistoryCompaction(thinnedReadings: 1, summarizedReadings: 0, summarizedHours: 0)

            let actualCompaction = try await sut.compact(now: hour.addingTimeInterval(86_400)).execute()

            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actualCompaction == expectedCompaction)
            #expect(actual == expected)
        }
    }

    // Two readings of the hour with conditions, alike but for one condition, appended in either
    // order: the one whose first differing condition is lower, or there where the other's isn't,
    // stays.
    @Test(arguments: [false, true])
    func ofTwoWeatherReadingsAlikeButForAConditionCompactionKeepsTheSameOneWhateverTheOrder(reversed: Bool) async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_206_400)
            let kept = PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(
                    temperature: Measurement(value: -0.5, unit: .celsius),
                    windGusts: Measurement(value: 30, unit: .kilometersPerHour)
                )
            )
            let removed = PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(temperature: Measurement(value: -0.5, unit: .celsius))
            )
            Container.pressureHistoryStore.useProduction()
            let sut = Container.pressureHistoryStore()
            for reading in reversed ? [removed, kept] : [kept, removed] {
                try await sut.append([reading]).execute()
            }
            let expected = [kept]

            _ = try await sut.compact(now: hour.addingTimeInterval(86_400)).execute()

            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expected)
        }
    }
}

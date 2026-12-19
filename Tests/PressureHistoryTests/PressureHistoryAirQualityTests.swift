import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// The air quality a weather reading carries: kept sealed with it (layout 3), read back with it, and
// left out of readings sealed before the store kept it (layout 2, which ends after the cloud
// cover). Stores written by that version are made here record by record, each plaintext laid out
// and sealed by hand under a real data key, as that version sealed them; only the data key store,
// which reaches the Keychain, is a mock. Each file store is in a directory of its own under the
// temporary directory, removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryAirQualityTests {
    @Test func everyAirQualityValueOfAWeatherReadingAndEachOneItLacksComeBackFromTheFile() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_206_400),
                source: .weather,
                location: Coordinate(latitude: 52.52, longitude: 13.41),
                conditions: WeatherConditions(relativeHumidity: 21),
                airQuality: AirQuality(
                    pm25: 9.9, pm10: 11.7, ozone: 35, nitrogenDioxide: 10.5, usAirQualityIndex: 42, alderPollen: 1, birchPollen: 2,
                    grassPollen: 3, mugwortPollen: 4, olivePollen: 5, ragweedPollen: 6
                )
            ),
            PressureReading(
                pressure: Measurement(value: 1_017.2, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_210_000),
                source: .weather,
                conditions: WeatherConditions(cloudCover: 5),
                airQuality: AirQuality(pm25: 15.1, ozone: 47, usAirQualityIndex: 64, ragweedPollen: 0)
            ),
            PressureReading(
                pressure: Measurement(value: 1_018.3, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_213_600),
                source: .weather,
                conditions: WeatherConditions(),
                airQuality: AirQuality()
            ),
            PressureReading(
                pressure: Measurement(value: 1_018.1, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_217_200),
                source: .weather,
                conditions: WeatherConditions(cloudCover: 7)
            ),
            PressureReading(
                pressure: Measurement(value: 84, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_217_260),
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

    @Test func readingsWithOrWithoutAirQualitySealToTheSameLength() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = [
            PressureReading(
                pressure: Measurement(value: 101.5, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 3_600),
                source: .weather,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                conditions: WeatherConditions(relativeHumidity: 40),
                airQuality: AirQuality(
                    pm25: 9.9, pm10: 11.7, ozone: 35, nitrogenDioxide: 10.5, usAirQualityIndex: 42, alderPollen: 1, birchPollen: 2,
                    grassPollen: 3, mugwortPollen: 4, olivePollen: 5, ragweedPollen: 6
                )
            ),
            PressureReading(
                pressure: Measurement(value: 101.4, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 7_200),
                source: .weather,
                airQuality: AirQuality(usAirQualityIndex: 40)
            ),
            PressureReading(pressure: Measurement(value: 99.5, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 7_260), source: .barometer)
        ]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        // The nonce, the 201-byte plaintext and the tag.
        let expected = [229, 229, 229]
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

    // Two readings sealed as layout 2 laid them out: a weather reading with every condition and a
    // location, and a barometer reading with neither.
    @Test func aStoreWrittenBeforeReadingsCarriedAirQualityReadsBackEveryReadingWithItsConditionsAndNone() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        func sealedAsLayoutTwo(
            kilopascals: Double,
            timestamp: Date,
            source: UInt8,
            location: Coordinate?,
            conditions: [Double]?
        ) throws -> SealedVersion.SealedPressureReading {
            let hour = Int((timestamp.timeIntervalSince1970 / 3_600).rounded(.down))
            let values = conditions ?? Array(repeating: 0, count: 8)
            let plaintext = Data([2]) + bigEndian(kilopascals) + bigEndian(timestamp.timeIntervalSinceReferenceDate)
                + Data([source, location == nil ? 0 : 1]) + bigEndian(location?.latitude ?? 0) + bigEndian(location?.longitude ?? 0)
                + Data([conditions == nil ? 0 : 1, conditions == nil ? 0 : 0xFF]) + values.reduce(Data()) { $0 + bigEndian($1) }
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
                pressure: Measurement(value: 101.57, unit: .kilopascals),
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
                pressure: Measurement(value: 84.25, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_206_430),
                source: .barometer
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
                context.insert(try sealedAsLayoutTwo(
                    kilopascals: 101.57,
                    timestamp: Date(timeIntervalSince1970: 1_797_206_400),
                    source: 2,
                    location: Coordinate(latitude: 39.74, longitude: -104.99),
                    conditions: [-0.5, 21, -20.2, -4.8, 3.6, 38.9, 0.2, 5]
                ))
                context.insert(try sealedAsLayoutTwo(
                    kilopascals: 84.25,
                    timestamp: Date(timeIntervalSince1970: 1_797_206_430),
                    source: 1,
                    location: nil,
                    conditions: nil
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

    // Plaintexts no version writes, each sealed properly beside an intact reading: layout 3's byte at
    // layout 2's length, layout 2's byte at layout 3's, a "has air quality" flag other than 0 or 1, a
    // reading without air quality with a value marked present, and a bit past the eleventh value's
    // set.
    @Test(arguments: [
        (UInt8(3), 101, UInt8(0), UInt16(0)),
        (UInt8(2), 192, UInt8(0), UInt16(0)),
        (UInt8(3), 192, UInt8(2), UInt16(0)),
        (UInt8(3), 192, UInt8(0), UInt16(0x8000)),
        (UInt8(3), 192, UInt8(1), UInt16(0x0010)),
        (UInt8(3), 192, UInt8(1), UInt16(0x0001))
    ])
    func aReadingWhoseAirQualityIsLaidOutAsNoVersionWritesIsLeftOutAndTheRestComeBack(
        layout: UInt8,
        length: Int,
        flag: UInt8,
        present: UInt16
    ) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let intact = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 18_001),
            source: .weather,
            conditions: WeatherConditions(cloudCover: 50),
            airQuality: AirQuality(usAirQualityIndex: 42)
        )
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        // A weather reading of 101.0 kPa at 1970-01-01T00:00:01Z with no location and no
        // conditions, then the air quality's flag, its two presence bytes and zeros, cut to
        // `length`.
        let reading: Data = Data([layout]) + bigEndian(101.0) + bigEndian(Date(timeIntervalSince1970: 1).timeIntervalSinceReferenceDate)
        let place: Data = Data([2, 0]) + bigEndian(0) + bigEndian(0)
        let conditions: Data = Data([0, 0]) + Data(count: 64)
        let airQuality: Data = Data([flag, UInt8(present >> 8), UInt8(present & 0xFF)]) + Data(count: 88)
        let laidOut = reading + place + conditions + airQuality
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

    // The hour's weather reading kept with its conditions before the store kept air quality, then
    // the same hour asked for again with both, at a higher pressure: compaction keeps the one with
    // air quality.
    @Test func ofAnHoursWeatherReadingsWithConditionsCompactionKeepsTheOneWithAirQualityWhateverItsPressure() async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_206_400)
            let withoutAirQuality = PressureReading(
                pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 21)
            )
            let withAirQuality = PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 21),
                airQuality: AirQuality()
            )
            Container.pressureHistoryStore.useProduction()
            let sut = Container.pressureHistoryStore()
            try await sut.append([withoutAirQuality]).execute()
            try await sut.append([withAirQuality]).execute()
            let expected = [withAirQuality]
            let expectedCompaction = PressureHistoryCompaction(thinnedReadings: 1, summarizedReadings: 0, summarizedHours: 0)

            let actualCompaction = try await sut.compact(now: hour.addingTimeInterval(86_400)).execute()

            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actualCompaction == expectedCompaction)
            #expect(actual == expected)
        }
    }

    // Conditions decide before the air quality does: of a reading with air quality alone and one
    // with conditions alone, the one with conditions stays.
    @Test func ofAnHoursWeatherReadingsCompactionKeepsConditionsOverAirQuality() async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_206_400)
            let withConditions = PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 21)
            )
            let withAirQuality = PressureReading(
                pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                airQuality: AirQuality(usAirQualityIndex: 40)
            )
            Container.pressureHistoryStore.useProduction()
            let sut = Container.pressureHistoryStore()
            try await sut.append([withAirQuality]).execute()
            try await sut.append([withConditions]).execute()
            let expected = [withConditions]

            _ = try await sut.compact(now: hour.addingTimeInterval(86_400)).execute()

            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expected)
        }
    }

    // Two readings of the hour with the same conditions and air quality but for one value, appended
    // in either order: the one whose first differing value is lower, or there where the other's
    // isn't, stays.
    @Test(arguments: [false, true])
    func ofTwoWeatherReadingsAlikeButForAnAirQualityValueCompactionKeepsTheSameOneWhateverTheOrder(reversed: Bool) async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_206_400)
            let kept = PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 21),
                airQuality: AirQuality(pm25: 9.9, ragweedPollen: 3)
            )
            let removed = PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 21),
                airQuality: AirQuality(pm25: 9.9)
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

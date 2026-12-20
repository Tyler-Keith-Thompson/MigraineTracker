import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// When the app retrieved a weather reading: kept sealed with it (layout 5), read back with it, left
// out of readings sealed before the store kept it (layout 4, which ends after the elevation), carried
// to another device, and what compaction keeps of an hour's estimate and its settled reading. Stores
// written by layout 4's version are made here record by record, each plaintext laid out and sealed by
// hand under a real data key; only the data key store, which reaches the Keychain, is a mock. Each
// file store is in a directory of its own under the temporary directory, removed in a `defer` however
// the test ends, then checked gone. 1_797_206_400 is 2026-12-13T00:00:00Z, the start of a GMT hour.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryRetrievalTests {
    @Test func aReadingsTimeOfRetrievalComesBackFromTheFileAndOneWithoutComesBackWithout() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_015.7, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_206_400),
                source: .weather,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                conditions: WeatherConditions(relativeHumidity: 21),
                airQuality: AirQuality(usAirQualityIndex: 42),
                elevation: Measurement(value: 1_597, unit: .meters),
                retrievedAt: Date(timeIntervalSince1970: 1_797_207_600.25)
            ),
            PressureReading(
                pressure: Measurement(value: 1_016.1, unit: .hectopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_210_000),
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

    // A weather reading sealed as layout 4 laid it out, with a location, a condition, an air
    // quality value and a height: it comes back with all four and no time of retrieval, so it counts
    // as settled.
    @Test func aStoreWrittenBeforeReadingsCarriedTheirTimeOfRetrievalReadsBackEveryReadingWithNone() async throws {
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
        let reading: Data = Data([4]) + bigEndian(101.57) + bigEndian(timestamp.timeIntervalSinceReferenceDate)
        let place: Data = Data([2, 1]) + bigEndian(39.74) + bigEndian(-104.99)
        let conditions: Data = Data([1, 0x40]) + bigEndian(0) + bigEndian(21) + Data(count: 48)
        let airQuality: Data = Data([1, 0x08, 0]) + Data(count: 32) + bigEndian(42) + Data(count: 48)
        let elevation: Data = Data([1]) + bigEndian(1_597)
        let plaintext = reading + place + conditions + airQuality + elevation
        let label = Data("SealedPressureReading".utf8)
        let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(hour).bigEndian) { Data($0) }
        let expectedLength = 201
        let expected = [PressureReading(
            pressure: Measurement(value: 101.57, unit: .kilopascals),
            timestamp: timestamp,
            source: .weather,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            conditions: WeatherConditions(relativeHumidity: 21),
            airQuality: AirQuality(usAirQualityIndex: 42),
            elevation: Measurement(value: 1_597, unit: .meters)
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
        let expectedProvisional: [Bool] = [false]
        #expect(actual.map(\.isProvisional) == expectedProvisional)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Plaintexts no version writes, each sealed properly beside an intact reading: layout 5's byte at
    // layout 4's length, layout 4's byte at layout 5's, and a "has retrieval time" flag other than 0
    // or 1.
    @Test(arguments: [
        (UInt8(5), 201, UInt8(0)),
        (UInt8(4), 210, UInt8(0)),
        (UInt8(5), 210, UInt8(2))
    ])
    func aReadingWhoseTimeOfRetrievalIsLaidOutAsNoVersionWritesIsLeftOutAndTheRestComeBack(layout: UInt8, length: Int, flag: UInt8) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let intact = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 18_001),
            source: .weather,
            retrievedAt: Date(timeIntervalSince1970: 18_002)
        )
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        // A weather reading of 101.0 kPa at 1970-01-01T00:00:01Z with no location, conditions, air
        // quality or height, then the retrieval time's flag and 2001-01-01T00:00:10Z, cut to `length`.
        let reading: Data = Data([layout]) + bigEndian(101.0) + bigEndian(Date(timeIntervalSince1970: 1).timeIntervalSinceReferenceDate)
        let place: Data = Data([2, 0]) + bigEndian(0) + bigEndian(0)
        let conditions: Data = Data([0, 0]) + Data(count: 64)
        let airQuality: Data = Data([0, 0, 0]) + Data(count: 88)
        let elevation: Data = Data([0]) + bigEndian(0)
        let retrieval: Data = Data([flag]) + bigEndian(10)
        let plaintext = (reading + place + conditions + airQuality + elevation + retrieval).prefix(length)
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

    // The 15:00 hour's estimate, retrieved at 15:20, then its settled reading, retrieved at 16:05,
    // higher or lower than the estimate, appended in either order: the settled one stays, whatever
    // its pressure.
    @Test(arguments: [(1_014.9, false), (1_014.9, true), (1_011.3, false), (1_011.3, true)])
    func compactionKeepsAnHoursSettledReadingOverItsEstimate(settledHectopascals: Double, reversed: Bool) async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_206_400)
            let estimate = PressureReading(
                pressure: Measurement(value: 1_013.2, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 21),
                airQuality: AirQuality(usAirQualityIndex: 40),
                retrievedAt: hour.addingTimeInterval(20 * 60)
            )
            let settled = PressureReading(
                pressure: Measurement(value: settledHectopascals, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 23),
                airQuality: AirQuality(usAirQualityIndex: 44),
                retrievedAt: hour.addingTimeInterval(65 * 60)
            )
            let readings = reversed ? [settled, estimate] : [estimate, settled]
            Container.pressureHistoryStore.useProduction()
            let sut = Container.pressureHistoryStore()
            for each in readings {
                try await sut.append([each]).execute()
            }
            let expected = [settled]

            _ = try await sut.compact(now: hour.addingTimeInterval(86_400)).execute()

            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expected)
        }
    }

    // A settled reading the air quality source failed for still stays over the estimate that has
    // the air and the conditions, so the hour asks for its air again rather than keep the
    // estimate's.
    @Test func compactionKeepsASettledReadingWithoutConditionsOrAirOverAnEstimateWithThem() async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_206_400)
            let estimate = PressureReading(
                pressure: Measurement(value: 1_010.0, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 21),
                airQuality: AirQuality(usAirQualityIndex: 40),
                retrievedAt: hour.addingTimeInterval(20 * 60)
            )
            let settled = PressureReading(
                pressure: Measurement(value: 1_014.0, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                retrievedAt: hour.addingTimeInterval(65 * 60)
            )
            Container.pressureHistoryStore.useProduction()
            let sut = Container.pressureHistoryStore()
            try await sut.append([estimate, settled]).execute()
            let expected = [settled]

            _ = try await sut.compact(now: hour.addingTimeInterval(86_400)).execute()

            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expected)
        }
    }

    // A settled reading kept before readings carried a time of retrieval, and an estimate of the same
    // hour retrieved at 15:20 (from another device, say): the settled one stays, though it has no
    // time to be later by, and the estimate the lower pressure.
    @Test func compactionKeepsASettledReadingWithNoTimeOfRetrievalOverAnEstimate() async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_206_400)
            let estimate = PressureReading(
                pressure: Measurement(value: 1_010.0, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 21),
                retrievedAt: hour.addingTimeInterval(20 * 60)
            )
            let settled = PressureReading(
                pressure: Measurement(value: 1_014.0, unit: .hectopascals),
                timestamp: hour,
                source: .weather,
                conditions: WeatherConditions(relativeHumidity: 25)
            )
            Container.pressureHistoryStore.useProduction()
            let sut = Container.pressureHistoryStore()
            try await sut.append([estimate, settled]).execute()
            let expected = [settled]

            _ = try await sut.compact(now: hour.addingTimeInterval(86_400)).execute()

            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expected)
        }
    }

    // Two estimates of the hour in progress, at 15:20 and 15:40, and two settled readings, one kept
    // before readings carried a time of retrieval and one retrieved at 16:05: the later of each pair
    // stays.
    @Test(arguments: [
        (1_797_207_600.0 as TimeInterval?, 1_797_208_800.0 as TimeInterval?),
        (nil, 1_797_210_300)
    ])
    func compactionKeepsTheLaterRetrievalOfTwoAlikeInStanding(earlier: TimeInterval?, later: TimeInterval?) async throws {
        try await withTestContainer {
            let hour = Date(timeIntervalSince1970: 1_797_206_400)
            func reading(_ hectopascals: Double, _ retrievedAt: TimeInterval?) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: hectopascals, unit: .hectopascals),
                    timestamp: hour,
                    source: .weather,
                    conditions: WeatherConditions(relativeHumidity: 21),
                    retrievedAt: retrievedAt.map(Date.init(timeIntervalSince1970:))
                )
            }
            Container.pressureHistoryStore.useProduction()
            let sut = Container.pressureHistoryStore()
            try await sut.append([reading(1_015.0, later), reading(1_012.0, earlier)]).execute()
            let expected = [reading(1_015.0, later)]

            _ = try await sut.compact(now: hour.addingTimeInterval(86_400)).execute()

            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            #expect(actual == expected)
        }
    }

    // As another of the person's devices receives it: a layout-5 record opens there with its time
    // of retrieval.
    @Test func aReadingsTimeOfRetrievalTravelsWithItsRecord() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/PressureHistory.store")
        let pad = directory.appending(path: "Pad/PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 1_013.2, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_400),
            source: .weather,
            conditions: WeatherConditions(relativeHumidity: 21),
            retrievedAt: Date(timeIntervalSince1970: 1_797_207_600)
        )
        let expected = [reading]
        var sent: [PressureHistoryRecord] = []
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            func store(_ url: URL, _ body: (any PressureHistoryStore) async throws -> Void) async throws {
                try await withTestContainer {
                    Container.pressureHistoryFileStore.useProduction()
                    Container.dataKeyStore.register { dataKeys }
                    try await body(Container.pressureHistoryFileStore(url))
                }
            }
            try await store(phone) { sut in
                try await sut.append([reading]).execute()
                sent = try await sut.unsyncedRecords(limit: 10).execute()
            }
            try await store(pad) { sut in try await sut.receive(sent).execute() }

            try await store(pad) { sut in
                actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(sent.map(\.kind) == [.reading])
        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

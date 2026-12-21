import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// The device family a barometer reading was taken on, kept sealed with it (reading layout 6, summary
// layout 2) and read back with it; readings sealed in layout 5 and summaries in layout 1, from before
// families, read back as the iPhone's. Older plaintexts are laid out and sealed by hand under a real
// data key; only the data key store, which reaches the Keychain, is a mock. Each file store is in a
// directory of its own under the temporary directory, removed in a `defer` however the test ends,
// then checked gone. An iPad's reading comes back only beside an iPhone's at the same place within
// the hour, so every barometer reading here is at one place, 39.74, -104.99, and each test holding an
// iPad's holds an iPhone's too.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryDeviceFamilyLayoutTests {
    @Test func eachReadingsFamilyComesBackFromTheFileAndAWeatherReadingHasNone() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected = [
            PressureReading(
                pressure: Measurement(value: 100.9, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_206_400),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPad
            ),
            PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_206_460),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            ),
            PressureReading(
                pressure: Measurement(value: 101.3, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1_797_206_520),
                source: .weather
            )
        ]
        let expectedFamilies: [DeviceFamily?] = [.iPad, .iPhone, nil]
        var actual: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append(expected).execute()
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
        #expect(actual.map(\.deviceFamily) == expectedFamilies)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A barometer reading of 101.0 kPa at 1970-01-01T00:00:01Z, filed in hour 0, at 39.74, -104.99,
    // with no conditions, air quality, height or time of retrieval, beside an iPhone's at 00:02, laid out as `layout` with `length` bytes
    // and a last byte of `family` when there is room for it. Layout 5's, from before families, reads
    // as the iPhone's; layout 6's names its family, 0 a barometer reading with none, which reads as
    // the iPhone's too.
    @Test(arguments: [
        (UInt8(5), 210, UInt8(0), DeviceFamily.iPhone),
        (6, 211, 1, .iPhone),
        (6, 211, 2, .iPad),
        (6, 211, 0, .iPhone)
    ])
    func aBarometerReadingReadsBackAsTheFamilyItsLayoutSays(layout: UInt8, length: Int, family: UInt8, expected: DeviceFamily) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        let reading: Data = Data([layout]) + bigEndian(101.0) + bigEndian(Date(timeIntervalSince1970: 1).timeIntervalSinceReferenceDate)
        let place: Data = Data([1, 1]) + bigEndian(39.74) + bigEndian(-104.99)
        let conditions: Data = Data([0, 0]) + Data(count: 64)
        let airQuality: Data = Data([0, 0, 0]) + Data(count: 88)
        let stamps: Data = Data([0]) + bigEndian(0) + Data([0]) + bigEndian(0) + Data([family])
        let plaintext = (reading + place + conditions + airQuality + stamps).prefix(length)
        let label = Data("SealedPressureReading".utf8)
        let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(0).bigEndian) { Data($0) }
        let fix = PressureReading(
            pressure: Measurement(value: 101.2, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 120),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: .iPhone
        )
        let expectedReadings = [
            PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: expected
            ),
            fix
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
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([fix]).execute()
                return try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expectedReadings)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Plaintexts no version writes, each sealed properly beside an intact reading: layout 6's byte at
    // layout 5's length, layout 5's byte at layout 6's, both damaged; and a family this version
    // doesn't know, left out as a later version's.
    @Test(arguments: [
        (UInt8(6), 210, UInt8(1)),
        (UInt8(5), 211, UInt8(1)),
        (UInt8(6), 211, UInt8(3)),
        (UInt8(6), 211, UInt8(255))
    ])
    func aReadingWhoseFamilyIsLaidOutAsNoVersionWritesIsLeftOutAndTheRestComeBack(layout: UInt8, length: Int, family: UInt8) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let intact = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 18_001),
            source: .barometer,
            deviceFamily: .iPhone
        )
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        let reading: Data = Data([layout]) + bigEndian(101.0) + bigEndian(Date(timeIntervalSince1970: 1).timeIntervalSinceReferenceDate)
        let place: Data = Data([1, 0]) + bigEndian(0) + bigEndian(0)
        let conditions: Data = Data([0, 0]) + Data(count: 64)
        let airQuality: Data = Data([0, 0, 0]) + Data(count: 88)
        let stamps: Data = Data([0]) + bigEndian(0) + Data([0]) + bigEndian(0) + Data([family])
        let plaintext = (reading + place + conditions + airQuality + stamps).prefix(length)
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

    // A summary of hour 2 (7200 s), mean 101.0, lowest 100.9, highest 101.1, of 3 readings, from the
    // barometer, at 39.74, -104.99, beside an iPhone's reading there at 03:00, laid out as `layout` with `length` bytes and a last byte of
    // `family` when there is room for it. Layout 1's, from before families, reads as the iPhone's;
    // a family of 0 or one this version doesn't know is left out, and a layout at another's length
    // is damaged, so none comes back.
    @Test(arguments: [
        (UInt8(1), 51, UInt8(0), DeviceFamily?.some(.iPhone)),
        (2, 52, 1, .iPhone),
        (2, 52, 2, .iPad),
        (2, 52, 0, nil),
        (2, 52, 3, nil),
        (2, 51, 1, nil),
        (1, 52, 1, nil)
    ])
    func aSummaryReadsBackAsTheFamilyItsLayoutSaysOrNotAtAll(layout: UInt8, length: Int, family: UInt8, expected: DeviceFamily?) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        let figures: Data = Data([layout]) + bigEndian(101.0) + bigEndian(100.9) + bigEndian(101.1)
            + withUnsafeBytes(of: UInt64(3).bigEndian) { Data($0) }
        let rest: Data = Data([1, 1]) + bigEndian(39.74) + bigEndian(-104.99) + Data([family])
        let plaintext = (figures + rest).prefix(length)
        let label = Data("SealedHourlyPressure".utf8)
        let authenticatedData = Data([UInt8(label.count)]) + label + withUnsafeBytes(of: Int64(2).bigEndian) { Data($0) }
        let expectedEntries = expected.map { family in
            [PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 7_200),
                mean: Measurement(value: 101.0, unit: .kilopascals),
                minimum: Measurement(value: 100.9, unit: .kilopascals),
                maximum: Measurement(value: 101.1, unit: .kilopascals),
                count: 3,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: family
            ))]
        } ?? []
        let fix = PressureReading(
            pressure: Measurement(value: 101.2, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 10_800),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: .iPhone
        )
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                context.insert(SealedVersion.SealedHourlyPressure(
                    hour: 2,
                    keyIdentifier: dataKey.identifier,
                    sealed: try dataKey.seal(plaintext, authenticating: authenticatedData)
                ))
                try context.save()
            }

            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([fix]).execute()
                return try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expectedEntries + [.reading(fix)])
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Compacted on the device, an iPad's hour comes back from the file as the iPad's summary.
    @Test func anIPadsSummaryComesBackFromTheFileAsTheIPads() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let reading = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_260),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: .iPad
        )
        // The iPhone at the same place in the next hour, so the iPad's hour is placed.
        let fix = PressureReading(
            pressure: Measurement(value: 100.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 10_800),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: .iPhone
        )
        let expected: [DeviceFamily?] = [.iPad, .iPhone]
        var actual: [DeviceFamily?] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([reading, fix]).execute()
                _ = try await sut.compact(now: now).execute()
            }
            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.pressureHistoryFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
                    .map { entry in
                        guard case .hourly(let hourly) = entry else { return nil }
                        return hourly.deviceFamily
                    }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

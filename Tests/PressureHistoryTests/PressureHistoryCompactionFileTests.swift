import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// Compaction on disk, over records this version wouldn't write itself: damaged, of a source it
// doesn't keep, with pressures that aren't numbers, under another key, or left by the rewrite of a
// store kept in the clear; and over a store that can't be written. Records are changed or put in
// with the test copies of this version's models (PlaintextStoreVersions.swift), and records of its
// own are sealed here under the store's key, laid out as SealedPressureReading.swift and
// SealedHourlyPressure.swift lay them out. The crypto is real; only the data key store, which
// reaches the Keychain, is a mock. Each test keeps its store in a directory of its own, removed in
// a `defer` however the test ends, then checked gone. Every test compacts at `now` 2026-12-15, so
// 1970's hours are summed up.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryCompactionFileTests {
    // An hour's summary whose mean isn't a number, as another device could sync in: the hour's new
    // reading is summed up on its own beside it rather than merged into a summary that isn't a
    // number, and the summary is left as it was. A second run changes nothing.
    @Test func aSummaryWhosePressuresAreNotFiniteIsLeftAsItIsAndNotMerged() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        // Layout 1: mean, lowest, highest, count, the barometer's code, no location.
        let plaintext = Data([1]) + bigEndian(.nan) + bigEndian(100) + bigEndian(102)
            + withUnsafeBytes(of: UInt64(5).bigEndian) { Data($0) } + Data([1, 0]) + bigEndian(0) + bigEndian(0)
        let label = Data("SealedHourlyPressure".utf8)
        let hour = withUnsafeBytes(of: Int64(0).bigEndian) { Data($0) }
        let notFinite = try dataKey.seal(plaintext, authenticating: Data([UInt8(label.count)]) + label + hour)
        let expectedChanges = [
            PressureHistoryCompaction(thinnedReadings: 0, summarizedReadings: 1, summarizedHours: 1),
            .unchanged
        ]
        let expectedFinite = [
            HourlyPressure(
                start: Date(timeIntervalSince1970: 0),
                mean: Measurement(value: 101.0, unit: .kilopascals),
                minimum: Measurement(value: 101.0, unit: .kilopascals),
                maximum: Measurement(value: 101.0, unit: .kilopascals),
                count: 1,
                source: .barometer,
                location: nil
            )
        ]
        let expectedKept = true
        let expectedSummaries = 2
        var actualChanges: [PressureHistoryCompaction] = []
        var actualFinite: [HourlyPressure] = []
        var actualKept = false
        var actualSummaries = 0
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }
            do {
                let context = try ModelContext(ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                ))
                context.insert(SealedVersion.SealedHourlyPressure(hour: 0, keyIdentifier: dataKey.identifier, sealed: notFinite))
                try context.save()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                actualChanges.append(try await sut.compact(now: now).execute())
                actualChanges.append(try await sut.compact(now: now).execute())
                actualFinite = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                    .compactMap { entry -> HourlyPressure? in
                        if case .hourly(let hourly) = entry, hourly.mean.value.isFinite { hourly } else { nil }
                    }
            }
            let summaries = try ModelContext(ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )).fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).map(\.sealed)
            actualKept = summaries.contains(notFinite)
            actualSummaries = summaries.count
        }

        #expect(actualChanges == expectedChanges)
        #expect(actualFinite == expectedFinite)
        #expect(actualKept == expectedKept)
        #expect(actualSummaries == expectedSummaries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // An old hour's summary can't be saved: the hour's readings stay as they were, and no summary
    // is written.
    @Test func aCompactionThatCannotSaveAnOldHoursSummaryKeepsItsReadingsAndWritesNoSummary() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        // A minute apart, so only summing up changes them.
        let readings = [
            PressureReading(pressure: Measurement(value: 100.9, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 1), source: .barometer),
            PressureReading(pressure: Measurement(value: 101.1, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 61), source: .barometer)
        ]
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expectedError = PressureHistoryError.cannotSave
        let expectedEntries = readings.map(PressureHistoryEntry.reading)
        var actualError: PressureHistoryError?
        var actualEntries: [PressureHistoryEntry] = []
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
                actualEntries = try await sut.entries(in: interval).execute()
            }
        }

        #expect(actualError == expectedError)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Three days of old readings, the second holding a record under another key: the first day is
    // summed up and saved before the second fails the run, and the third is never reached.
    @Test func aCompactionFailingOnALaterDayKeepsTheDaysBeforeItAndLeavesTheRest() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        // Hours 472_222, 472_270 and 472_318: two days apart, each a page of its own.
        let dayStarts = [1_699_999_200.0, 1_700_172_000, 1_700_344_800]
        let readings = dayStarts.flatMap { start in
            [0.0, 60].map { offset in
                PressureReading(
                    pressure: Measurement(value: 101, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: start + offset),
                    source: .barometer
                )
            }
        }
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
            .dataKey(identifiedBy: .any).willThrow(.missing)
        let expectedError = PressureHistoryError.wrongDataKey
        let expectedSummaryHours = [472_222]
        let expectedReadingHours = [472_270, 472_270, 472_270, 472_318, 472_318]
        var actualError: PressureHistoryError?
        var actualSummaryHours: [Int] = []
        var actualReadingHours: [Int] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append(readings).execute()
            }
            do {
                let context = try ModelContext(ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                ))
                context.insert(SealedVersion.SealedPressureReading(
                    hour: 472_270,
                    keyIdentifier: DataKey().identifier,
                    sealed: Data(repeating: 0, count: 63)
                ))
                try context.save()
            }

            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    _ = try await Container.pressureHistoryFileStore(url).compact(now: now).execute()
                } catch {
                    actualError = error as? PressureHistoryError
                }
            }
            let context = try ModelContext(ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            ))
            actualSummaryHours = try context.fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).map(\.hour).sorted()
            actualReadingHours = try context.fetch(FetchDescriptor<SealedVersion.SealedPressureReading>()).map(\.hour).sorted()
        }

        #expect(actualError == expectedError)
        #expect(actualSummaryHours == expectedSummaryHours)
        #expect(actualReadingHours == expectedReadingHours)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A reading and a summary of a source the history doesn't keep, in an hour summed up: both stay
    // as they were, and the barometer's summary leaves them out. Code 4 is a source this version
    // doesn't know, as a later version could sync in; 3 is the forecast's, which no version keeps.
    @Test(arguments: [UInt8(3), UInt8(4)])
    func recordsOfASourceTheHistoryDoesNotKeepInAnOldHourAreLeftAsTheyAre(sourceCode: UInt8) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let barometer = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        func bigEndian(_ value: Double) -> Data {
            withUnsafeBytes(of: value.bitPattern.bigEndian) { Data($0) }
        }
        let hour = withUnsafeBytes(of: Int64(0).bigEndian) { Data($0) }
        // Layout 1 with the source code, and no location: a reading of 90 kilopascals taken 30
        // seconds into 1970, and a summary of the hour.
        let readingLabel = Data("SealedPressureReading".utf8)
        let unknownReading = try dataKey.seal(
            Data([1]) + bigEndian(90) + bigEndian(Date(timeIntervalSince1970: 30).timeIntervalSinceReferenceDate)
                + Data([sourceCode, 0]) + bigEndian(0) + bigEndian(0),
            authenticating: Data([UInt8(readingLabel.count)]) + readingLabel + hour
        )
        let summaryLabel = Data("SealedHourlyPressure".utf8)
        let unknownSummary = try dataKey.seal(
            Data([1]) + bigEndian(90) + bigEndian(89) + bigEndian(91) + withUnsafeBytes(of: UInt64(4).bigEndian) { Data($0) }
                + Data([sourceCode, 0]) + bigEndian(0) + bigEndian(0),
            authenticating: Data([UInt8(summaryLabel.count)]) + summaryLabel + hour
        )
        let expectedEntries = [
            PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 0),
                mean: Measurement(value: 101.0, unit: .kilopascals),
                minimum: Measurement(value: 101.0, unit: .kilopascals),
                maximum: Measurement(value: 101.0, unit: .kilopascals),
                count: 1,
                source: .barometer,
                location: nil
            ))
        ]
        let expectedReadings = [unknownReading]
        let expectedUnknownSummaryKept = true
        let expectedSummaries = 2
        var actualEntries: [PressureHistoryEntry] = []
        var actualReadings: [Data] = []
        var actualUnknownSummaryKept = false
        var actualSummaries = 0
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([barometer]).execute()
            }
            do {
                let context = try ModelContext(ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                ))
                context.insert(SealedVersion.SealedPressureReading(hour: 0, keyIdentifier: dataKey.identifier, sealed: unknownReading))
                context.insert(SealedVersion.SealedHourlyPressure(hour: 0, keyIdentifier: dataKey.identifier, sealed: unknownSummary))
                try context.save()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                _ = try await sut.compact(now: now).execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            let context = try ModelContext(ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            ))
            actualReadings = try context.fetch(FetchDescriptor<SealedVersion.SealedPressureReading>()).map(\.sealed)
            let summaries = try context.fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).map(\.sealed)
            actualUnknownSummaryKept = summaries.contains(unknownSummary)
            actualSummaries = summaries.count
        }

        #expect(actualEntries == expectedEntries)
        #expect(actualReadings == expectedReadings)
        #expect(actualUnknownSummaryKept == expectedUnknownSummaryKept)
        #expect(actualSummaries == expectedSummaries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A reading damaged in the file, in an hour summed up: it stays where it is, as it was, and the
    // hour's summary is of the readings that open.
    @Test func aDamagedReadingInAnOldHourIsLeftAsItIsAndOutOfTheSummary() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let damaged = PressureReading(
            pressure: Measurement(value: 150.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let intact = [
            PressureReading(pressure: Measurement(value: 100.0, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 61), source: .barometer),
            PressureReading(pressure: Measurement(value: 102.0, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 121), source: .barometer)
        ]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedEntries = [
            PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 0),
                mean: Measurement(value: 101.0, unit: .kilopascals),
                minimum: Measurement(value: 100.0, unit: .kilopascals),
                maximum: Measurement(value: 102.0, unit: .kilopascals),
                count: 2,
                source: .barometer,
                location: nil
            ))
        ]
        var expectedReadings: [Data] = []
        var actualEntries: [PressureHistoryEntry] = []
        var actualReadings: [Data] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(url).append([damaged]).execute()
            }
            // One bit of its ciphertext flipped, with this version's model.
            do {
                let context = try ModelContext(ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                ))
                let stored = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedPressureReading>()).first)
                var sealed = stored.sealed
                sealed[sealed.startIndex + 20] ^= 0x01
                stored.sealed = sealed
                try context.save()
                expectedReadings = [sealed]
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append(intact).execute()
                _ = try await sut.compact(now: now).execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            actualReadings = try ModelContext(ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )).fetch(FetchDescriptor<SealedVersion.SealedPressureReading>()).map(\.sealed)
        }

        #expect(actualEntries == expectedEntries)
        #expect(actualReadings == expectedReadings)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A store kept in the clear is rewritten sealed through Core Data when it first opens; the
    // rewritten store compacts like one this version wrote.
    @Test func aStoreRewrittenFromOneKeptInTheClearCompacts() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedChange = PressureHistoryCompaction(thinnedReadings: 1, summarizedReadings: 2, summarizedHours: 1)
        let expectedEntries = [
            PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 0),
                mean: Measurement(value: 101.0, unit: .kilopascals),
                minimum: Measurement(value: 100.0, unit: .kilopascals),
                maximum: Measurement(value: 102.0, unit: .kilopascals),
                count: 2,
                source: .barometer,
                location: Coordinate(latitude: 40.71, longitude: -74.01)
            ))
        ]
        var actualChange: PressureHistoryCompaction?
        var actualEntries: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            do {
                let context = try ModelContext(ModelContainer(
                    for: LocationVersion.StoredPressureReading.self,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                ))
                // Two in 1970's first minute, the later one thinned, and one in its second.
                context.insert(LocationVersion.StoredPressureReading(
                    kilopascals: 100.0,
                    timestamp: Date(timeIntervalSince1970: 1),
                    source: "barometer",
                    latitude: 40.71,
                    longitude: -74.01
                ))
                context.insert(LocationVersion.StoredPressureReading(
                    kilopascals: 105.0,
                    timestamp: Date(timeIntervalSince1970: 30),
                    source: "barometer",
                    latitude: nil,
                    longitude: nil
                ))
                context.insert(LocationVersion.StoredPressureReading(
                    kilopascals: 102.0,
                    timestamp: Date(timeIntervalSince1970: 61),
                    source: "barometer",
                    latitude: nil,
                    longitude: nil
                ))
                try context.save()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                actualChange = try await sut.compact(now: now).execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualChange == expectedChange)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

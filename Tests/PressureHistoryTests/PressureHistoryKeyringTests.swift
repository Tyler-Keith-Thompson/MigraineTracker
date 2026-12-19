import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// A device can hold more than one data key once another of the person's devices shares one, and the
// current key, which new records are sealed under, can change then. Each record names its key, so
// one sealed under any key the device holds still opens. The crypto is real; only the data key
// store, which reaches the Keychain, is a mock. Each test keeps its store in a directory of its own
// under the temporary directory, removed in a `defer` however the test ends, then checked gone.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryKeyringTests {
    @Test func readingsSealedUnderAnEarlierKeyStillHeldReadBesideThoseSealedUnderTheCurrentOne() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let earlier = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let later = PressureReading(
            pressure: Measurement(value: 100.5, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_200),
            source: .barometer
        )
        let earlierKey = DataKey()
        let currentKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(earlierKey)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willReturn(currentKey)
            .dataKey(identifiedBy: .value(earlierKey.identifier)).willReturn(earlierKey)
        let expectedReadings = [earlier, later]
        let expectedKeys = [earlierKey.identifier, currentKey.identifier]
        var actualReadings: [PressureReading] = []
        var actualKeys: [Data] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([earlier]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([later]).execute()
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            actualKeys = try ModelContext(ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )).fetch(FetchDescriptor<SealedVersion.SealedPressureReading>(sortBy: [SortDescriptor(\.hour)])).map(\.keyIdentifier)
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualKeys == expectedKeys)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func compactionSumsUpReadingsSealedUnderAnEarlierKeyStillHeldUnderTheCurrentOne() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let earlierKey = DataKey()
        let currentKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(earlierKey)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willReturn(currentKey)
            .dataKey(identifiedBy: .value(earlierKey.identifier)).willReturn(earlierKey)
        let expectedChange = PressureHistoryCompaction(thinnedReadings: 0, summarizedReadings: 1, summarizedHours: 1)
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
        let expectedKeys = [currentKey.identifier]
        var actualChange: PressureHistoryCompaction?
        var actualEntries: [PressureHistoryEntry] = []
        var actualKeys: [Data] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                try await Container.pressureHistoryFileStore(url).append([reading]).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                actualChange = try await sut.compact(now: now).execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            actualKeys = try ModelContext(ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )).fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).map(\.keyIdentifier)
        }

        #expect(actualChange == expectedChange)
        #expect(actualEntries == expectedEntries)
        #expect(actualKeys == expectedKeys)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The hour's summary was made under the earlier key: it reads under it, and merges with a
    // reading kept since under the current key into one summary sealed under the current one.
    @Test func aSummarySealedUnderAnEarlierKeyStillHeldReadsAndMergesWithReadingsKeptSince() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let first = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let second = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 120),
            source: .barometer
        )
        let earlierKey = DataKey()
        let currentKey = DataKey()
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(earlierKey)
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willReturn(currentKey)
            .dataKey(identifiedBy: .value(earlierKey.identifier)).willReturn(earlierKey)
        let expectedBefore = [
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
        let expectedAfter = [
            PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 0),
                mean: Measurement(value: 100.5, unit: .kilopascals),
                minimum: Measurement(value: 100.0, unit: .kilopascals),
                maximum: Measurement(value: 101.0, unit: .kilopascals),
                count: 2,
                source: .barometer,
                location: nil
            ))
        ]
        let expectedKeys = [currentKey.identifier]
        var actualBefore: [PressureHistoryEntry] = []
        var actualAfter: [PressureHistoryEntry] = []
        var actualKeys: [Data] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([first]).execute()
                _ = try await sut.compact(now: now).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                let sut = Container.pressureHistoryFileStore(url)
                actualBefore = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                try await sut.append([second]).execute()
                _ = try await sut.compact(now: now).execute()
                actualAfter = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
            actualKeys = try ModelContext(ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )).fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).map(\.keyIdentifier)
        }

        #expect(actualBefore == expectedBefore)
        #expect(actualAfter == expectedAfter)
        #expect(actualKeys == expectedKeys)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

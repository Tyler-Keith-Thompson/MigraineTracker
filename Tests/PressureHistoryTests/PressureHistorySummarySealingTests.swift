import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// Hourly summaries on disk: sealed as readings are, checked against the store's key when it opens,
// and left out of a read when changed. The crypto is real; only the data key store, which reaches
// the Keychain, is a mock. Each test keeps its store in a directory of its own, removed in a
// `defer` however the test ends, then checked gone. A summary is made by compacting, at `now`
// 2026-12-15, a reading taken in 1970's first hour.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistorySummarySealingTests {
    @Test func aSummaryChangedInTheFileIsLeftOutAndTheRestComeBack() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let old = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let recent = PressureReading(
            pressure: Measurement(value: 101.1, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_340_000),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected = [PressureHistoryEntry.reading(recent)]
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([old, recent]).execute()
                _ = try await sut.compact(now: now).execute()
            }
            // One bit of the summary's ciphertext flipped, with this version's model
            // (PlaintextStoreVersions.swift).
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let stored = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).first)
                var sealed = stored.sealed
                sealed[sealed.startIndex + 20] ^= 0x01
                stored.sealed = sealed
                try context.save()
            }

            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.pressureHistoryFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aSummaryChangedInTheFileIsLeftWhereItIsByTheNextCompaction() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let old = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedChange = PressureHistoryCompaction.unchanged
        let expectedRecords = 1
        var actualChange: PressureHistoryCompaction?
        var actualRecords: Int?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([old]).execute()
                _ = try await sut.compact(now: now).execute()
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let stored = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).first)
                var sealed = stored.sealed
                sealed[sealed.startIndex + 20] ^= 0x01
                stored.sealed = sealed
                try context.save()
            }

            actualChange = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.pressureHistoryFileStore(url).compact(now: now).execute()
            }
            let container = try ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )
            actualRecords = try ModelContext(container).fetchCount(FetchDescriptor<SealedVersion.SealedHourlyPressure>())
        }

        #expect(actualChange == expectedChange)
        #expect(actualRecords == expectedRecords)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The store keeps only summaries once all its readings are summed up, so the check when it
    // opens reads a summary's key.
    @Test func aStoreOfSummariesAloneReopenedUnderAnotherKeyThrowsWrongDataKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let old = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader).dataKey().willReturn(DataKey())
            .dataKey(identifiedBy: .any).willThrow(.missing)
        let expected = PressureHistoryError.wrongDataKey
        var actual: PressureHistoryError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([old]).execute()
                _ = try await sut.compact(now: now).execute()
            }

            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                do {
                    _ = try await Container.pressureHistoryFileStore(url)
                        .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                        .execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A store of summaries alone holds sealed records, so no new key is made over them.
    @Test func aStoreOfSummariesAloneWithNoKeptKeyThrowsMissingDataKey() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let old = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let writer = MockDataKeyStore()
        given(writer).dataKey().willReturn(DataKey())
        let reader = MockDataKeyStore()
        given(reader)
            .dataKey().willThrow(DataKeyError.missing)
            .makeDataKey(for: .any).willReturn(DataKey())
        let expected = PressureHistoryError.missingDataKey
        var actual: PressureHistoryError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { writer }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([old]).execute()
                _ = try await sut.compact(now: now).execute()
            }

            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { reader }
                do {
                    _ = try await Container.pressureHistoryFileStore(url)
                        .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                        .execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
            }
        }

        #expect(actual == expected)
        verify(reader).makeDataKey(for: .any).called(.never)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A summary later in the store under another key: the check when the store opens reads the
    // earliest of each kind, so the read meets this one.
    // Unheld, or held but answered with another key than it names, as a keyring that went wrong
    // might: the record's own check finds that one.
    @Test(arguments: [false, true])
    func aSummarySealedUnderAnotherKeyAmongTheStoresThrowsWrongDataKey(keyringAnswersAnotherKey: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let readings = [
            PressureReading(pressure: Measurement(value: 101.0, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 1), source: .barometer),
            PressureReading(
                pressure: Measurement(value: 101.1, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 18_001),
                source: .barometer
            )
        ]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        if keyringAnswersAnotherKey {
            given(dataKeys).dataKey(identifiedBy: .any).willReturn(DataKey())
        } else {
            given(dataKeys).dataKey(identifiedBy: .any).willThrow(.missing)
        }
        let expected = PressureHistoryError.wrongDataKey
        var actual: PressureHistoryError?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append(readings).execute()
                _ = try await sut.compact(now: now).execute()
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let descriptor = FetchDescriptor<SealedVersion.SealedHourlyPressure>(predicate: #Predicate { $0.hour == 5 })
                let later = try #require(try context.fetch(descriptor).first)
                later.keyIdentifier = DataKey().identifier
                try context.save()
            }

            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                do {
                    _ = try await Container.pressureHistoryFileStore(url)
                        .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                        .execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A summary's sealed bytes put in a reading's record of the same hour, and a reading's in a
    // summary's: each is sealed bound to its own kind's label, so neither opens as the other.
    @Test func aSummaryPassedOffAsAReadingOrAReadingAsASummaryIsLeftOut() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let readings = [
            PressureReading(pressure: Measurement(value: 101.0, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 1), source: .barometer),
            PressureReading(pressure: Measurement(value: 101.4, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 2), source: .weather)
        ]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected: [PressureHistoryEntry] = []
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append(readings).execute()
                _ = try await sut.compact(now: now).execute()
            }
            // Hour 0 holds the barometer's summary and the weather's reading; their sealed bytes
            // swapped, with this version's models (PlaintextStoreVersions.swift).
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let summary = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).first)
                let reading = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedPressureReading>()).first)
                let summarySealed = summary.sealed
                summary.sealed = reading.sealed
                reading.sealed = summarySealed
                try context.save()
            }

            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.pressureHistoryFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A store written before hourly summaries has the readings' table alone. It opens by
    // lightweight migration, which adds the summaries' table, and compacts like any other. The
    // reading is sealed by the store in a file of its own, then its record written into a store of
    // the readings' model alone (PlaintextStoreVersions.swift).
    @Test func aStoreWrittenBeforeSummariesOpensAndCompacts() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let sealer = directory.appending(path: "Sealer.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedReadings = [reading]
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
        var actualReadings: [PressureReading] = []
        var actualEntries: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                try await Container.pressureHistoryFileStore(sealer).append([reading]).execute()
            }
            do {
                let records = try ModelContext(ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: sealer, cloudKitDatabase: .none)
                )).fetch(FetchDescriptor<SealedVersion.SealedPressureReading>())
                let context = try ModelContext(ModelContainer(
                    for: SealedVersion.SealedPressureReading.self,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                ))
                for record in records {
                    context.insert(SealedVersion.SealedPressureReading(hour: record.hour, keyIdentifier: record.keyIdentifier, sealed: record.sealed))
                }
                try context.save()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                _ = try await sut.compact(now: now).execute()
                actualEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualReadings == expectedReadings)
        #expect(actualEntries == expectedEntries)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aSummaryMovedToAnotherHourInTheFileIsLeftOut() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let old = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expected: [PressureHistoryEntry] = []
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([old]).execute()
                _ = try await sut.compact(now: now).execute()
            }
            // Filed an hour later, with this version's model (PlaintextStoreVersions.swift).
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let stored = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).first)
                stored.hour += 1
                try context.save()
            }

            actual = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                return try await Container.pressureHistoryFileStore(url)
                    .entries(in: DateInterval(start: .distantPast, end: .distantFuture))
                    .execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Two summaries of one hour, as a sync from another device could leave: the next run merges
    // them into one, weighted by count. The second is a copy of the first, put in by hand.
    @Test func twoSummariesOfOneHourAreMergedIntoOne() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let old = [
            PressureReading(pressure: Measurement(value: 100.0, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 1), source: .barometer),
            PressureReading(pressure: Measurement(value: 102.0, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 61), source: .barometer)
        ]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let expectedChange = PressureHistoryCompaction(thinnedReadings: 0, summarizedReadings: 0, summarizedHours: 1)
        let expected = [
            PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 0),
                mean: Measurement(value: 101.0, unit: .kilopascals),
                minimum: Measurement(value: 100.0, unit: .kilopascals),
                maximum: Measurement(value: 102.0, unit: .kilopascals),
                count: 4,
                source: .barometer,
                location: nil
            ))
        ]
        var actualChange: PressureHistoryCompaction?
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append(old).execute()
                _ = try await sut.compact(now: now).execute()
            }
            do {
                let container = try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                )
                let context = ModelContext(container)
                let stored = try #require(try context.fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).first)
                context.insert(SealedVersion.SealedHourlyPressure(hour: stored.hour, keyIdentifier: stored.keyIdentifier, sealed: stored.sealed))
                try context.save()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                actualChange = try await sut.compact(now: now).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualChange == expectedChange)
        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func summariesWithAndWithoutALocationSealToTheSameLength() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        // In two of 1970's hours, so each is summed up on its own.
        let readings = [
            PressureReading(
                pressure: Measurement(value: 101.987, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 1),
                source: .barometer,
                location: Coordinate(latitude: 47.61, longitude: -122.33)
            ),
            PressureReading(pressure: Measurement(value: 99.5, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 3_601), source: .barometer)
        ]
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        // The nonce, the 51-byte plaintext and the tag.
        let expected = [79, 79]
        var actual: [Int] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append(readings).execute()
                _ = try await sut.compact(now: now).execute()
            }
            // Read with this version's model (PlaintextStoreVersions.swift).
            let container = try ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )
            actual = try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).map(\.sealed.count)
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aSummaryIsSealedBoundToTheLabelsLengthTheLabelAndTheHour() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_200),
            source: .barometer
        )
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let label = Data("SealedHourlyPressure".utf8)
        let hour = withUnsafeBytes(of: Int64(2).bigEndian) { Data($0) }
        // With the label's length first, without it, and with the readings' label in its place.
        let readingLabel = Data("SealedPressureReading".utf8)
        let candidates = [
            Data([UInt8(label.count)]) + label + hour,
            label + hour,
            Data([UInt8(readingLabel.count)]) + readingLabel + hour
        ]
        let expected = [true, false, false]
        var actual: [Bool] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([reading]).execute()
                _ = try await sut.compact(now: now).execute()
            }
            // Read with this version's model (PlaintextStoreVersions.swift).
            let container = try ModelContainer(
                for: SealedVersion.schema,
                configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
            )
            let stored = try #require(try ModelContext(container).fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()).first)
            actual = candidates.map { authenticatedData in (try? dataKey.open(stored.sealed, authenticating: authenticatedData)) != nil }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

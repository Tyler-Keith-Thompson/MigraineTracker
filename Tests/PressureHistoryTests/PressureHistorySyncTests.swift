import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import SwiftData
import Testing

// The history's records as they travel between the person's devices: what goes out, what is marked
// once the others hold it, and how what arrives is kept. Two devices are two file stores, each in a
// directory of its own under the temporary directory, removed in a `defer` however the test ends,
// then checked gone; both hold the same data key, through a mocked data key store, as two devices
// that share it do. The crypto is real.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistorySyncTests {
    @Test func anAppendedReadingGoesOutOnceAndNotAgainOnceMarkedSynced() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKey = DataKey()
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(dataKey)
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_200),
            source: .barometer
        )
        let expectedKind = PressureHistoryRecord.Kind.reading
        let expectedHour = 2
        let expectedAfter: [PressureHistoryRecord] = []
        var actualFirst: [PressureHistoryRecord] = []
        var actualAfter: [PressureHistoryRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([reading]).execute()

                actualFirst = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markSynced(actualFirst).execute()
                actualAfter = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }
        let record = try #require(actualFirst.first)

        #expect(actualFirst.count == 1)
        #expect(!record.name.isEmpty)
        #expect(record.kind == expectedKind)
        #expect(record.hour == expectedHour)
        #expect(record.keyIdentifier == dataKey.identifier)
        #expect(actualAfter == expectedAfter)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func unsyncedRecordsGivesNoMoreThanItsLimit() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = (1 ... 3).map { minute in
            PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: Double(minute) * 60),
                source: .barometer
            )
        }
        let expected = [2, 0, 3]
        var actual: [Int] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append(readings).execute()

                actual.append(try await sut.unsyncedRecords(limit: 2).execute().count)
                actual.append(try await sut.unsyncedRecords(limit: 0).execute().count)
                actual.append(try await sut.unsyncedRecords(limit: 10).execute().count)
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aReadingWrittenOnOneDeviceReadsBackOnAnotherThatReceivesItsRecordOnce() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/PressureHistory.store")
        let pad = directory.appending(path: "Pad/PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 100.8, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_206_430),
            source: .barometer,
            location: Coordinate(latitude: 40.71, longitude: -74.01)
        )
        let expected = [reading]
        let expectedUnsynced: [PressureHistoryRecord] = []
        var actual: [PressureReading] = []
        var actualUnsynced: [PressureHistoryRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let records = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(phone)
                try await sut.append([reading]).execute()
                return try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(pad)
                try await sut.receive(records + records).execute()
                try await sut.receive(records).execute()
                actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                actualUnsynced = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(actual == expected)
        #expect(actualUnsynced == expectedUnsynced)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // An old hour summed up on one device reaches another that never held its readings.
    @Test func aSummaryGoesOutAndReadsBackOnADeviceWithNothingInItsHour() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/PressureHistory.store")
        let pad = directory.appending(path: "Pad/PressureHistory.store")
        let readings = [100.0, 102.0].enumerated().map { minute, kilopascals in
            PressureReading(
                pressure: Measurement(value: kilopascals, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: Double(minute) * 60),
                source: .barometer
            )
        }
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        let expectedKinds: [PressureHistoryRecord.Kind] = [.hourly]
        let expected = [PressureHistoryEntry.hourly(HourlyPressure(
            start: Date(timeIntervalSince1970: 0),
            mean: Measurement(value: 101.0, unit: .kilopascals),
            minimum: Measurement(value: 100.0, unit: .kilopascals),
            maximum: Measurement(value: 102.0, unit: .kilopascals),
            count: 2,
            source: .barometer,
            location: nil
        ))]
        var actualKinds: [PressureHistoryRecord.Kind] = []
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let records = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(phone)
                try await sut.append(readings).execute()
                _ = try await sut.compact(now: now).execute()
                return try await sut.unsyncedRecords(limit: 10).execute()
            }
            actualKinds = records.map(\.kind)

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(pad)
                try await sut.receive(records).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actualKinds == expectedKinds)
        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Both devices sum up the same synced readings; the second summary would count them twice.
    @Test func aSummaryOfAnHourHoldingTheBarometersReadingsHereIsPassedOver() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/PressureHistory.store")
        let pad = directory.appending(path: "Pad/PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        let expected = [PressureHistoryEntry.reading(reading)]
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let records = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(phone)
                try await sut.append([reading]).execute()
                _ = try await sut.compact(now: now).execute()
                return try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(pad)
                try await sut.append([reading]).execute()
                try await sut.receive(records).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aSecondSummaryOfAnHourAlreadySummedUpHereIsPassedOver() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/PressureHistory.store")
        let pad = directory.appending(path: "Pad/PressureHistory.store")
        let phoneReading = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let padReading = PressureReading(
            pressure: Measurement(value: 102.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        let expected = [PressureHistoryEntry.hourly(HourlyPressure(
            start: Date(timeIntervalSince1970: 0),
            mean: Measurement(value: 102.0, unit: .kilopascals),
            minimum: Measurement(value: 102.0, unit: .kilopascals),
            maximum: Measurement(value: 102.0, unit: .kilopascals),
            count: 1,
            source: .barometer,
            location: nil
        ))]
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let records = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(phone)
                try await sut.append([phoneReading]).execute()
                _ = try await sut.compact(now: now).execute()
                return try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(pad)
                try await sut.append([padReading]).execute()
                _ = try await sut.compact(now: now).execute()
                try await sut.receive(records).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A new device, say, fetching everything: the phone's summary of an hour arrives before the
    // phone's own readings of it, still in iCloud by their names. The summary holds them already.
    @Test func aBarometersReadingOfAnHourSummedUpHereIsPassedOverAndTheWeathersIsKept() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/PressureHistory.store")
        let pad = directory.appending(path: "Pad/PressureHistory.store")
        let barometer = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let weather = PressureReading(
            pressure: Measurement(value: 101.5, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 0),
            source: .weather
        )
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        let expectedSummary = PressureHistoryEntry.hourly(HourlyPressure(
            start: Date(timeIntervalSince1970: 0),
            mean: Measurement(value: 100.0, unit: .kilopascals),
            minimum: Measurement(value: 100.0, unit: .kilopascals),
            maximum: Measurement(value: 100.0, unit: .kilopascals),
            count: 1,
            source: .barometer,
            location: nil
        ))
        let expectedCount = 2
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let (readings, summaries) = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(phone)
                try await sut.append([barometer, weather]).execute()
                let readings = try await sut.unsyncedRecords(limit: 10).execute()
                _ = try await sut.compact(now: now).execute()
                let summaries = try await sut.unsyncedRecords(limit: 10).execute().filter { $0.kind == .hourly }
                return (readings, summaries)
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(pad)
                try await sut.receive(summaries).execute()
                try await sut.receive(readings).execute()
                _ = try await sut.compact(now: now).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual.count == expectedCount)
        #expect(actual.contains(expectedSummary))
        #expect(actual.contains(.reading(weather)))
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // In one batch, whichever of an hour's summary and its barometer reading comes first stands.
    @Test(arguments: [true, false])
    func ofAnHoursSummaryAndItsBarometersReadingInOneBatchTheFirstStands(summaryFirst: Bool) async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let reading = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        let summary = PressureHistoryEntry.hourly(HourlyPressure(
            start: Date(timeIntervalSince1970: 0),
            mean: Measurement(value: 100.0, unit: .kilopascals),
            minimum: Measurement(value: 100.0, unit: .kilopascals),
            maximum: Measurement(value: 100.0, unit: .kilopascals),
            count: 1,
            source: .barometer,
            location: nil
        ))
        let expected = summaryFirst ? [summary] : [PressureHistoryEntry.reading(reading)]
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let batch = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Phone/PressureHistory.store"))
                try await sut.append([reading]).execute()
                let readings = try await sut.unsyncedRecords(limit: 10).execute()
                _ = try await sut.compact(now: now).execute()
                let summaries = try await sut.unsyncedRecords(limit: 10).execute()
                return summaryFirst ? summaries + readings : readings + summaries
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Pad/PressureHistory.store"))
                try await sut.receive(batch).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Sync turned off and on fetches everything again: the device's own readings, compacted away
    // here into the hour's summary, come back by names it no longer holds, and the summary by a
    // name it does. The hour still counts each reading once, after the next compaction too.
    @Test func aRefetchOfReadingsCompactedAwayHereCountsNoneTwice() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let readings = [
            PressureReading(pressure: Measurement(value: 100.0, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 60), source: .barometer),
            PressureReading(pressure: Measurement(value: 102.0, unit: .kilopascals), timestamp: Date(timeIntervalSince1970: 120), source: .barometer)
        ]
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        let expected = [PressureHistoryEntry.hourly(HourlyPressure(
            start: Date(timeIntervalSince1970: 0),
            mean: Measurement(value: 101.0, unit: .kilopascals),
            minimum: Measurement(value: 100.0, unit: .kilopascals),
            maximum: Measurement(value: 102.0, unit: .kilopascals),
            count: 2,
            source: .barometer,
            location: nil
        ))]
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Phone/PressureHistory.store"))
                try await sut.append(readings).execute()
                let sent = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markSynced(sent).execute()
                _ = try await sut.compact(now: now).execute()
                let summaries = try await sut.unsyncedRecords(limit: 10).execute()

                try await sut.receive(sent + summaries).execute()
                _ = try await sut.compact(now: now).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aRecordUnderAKeyThisDeviceDoesNotHoldThrowsWrongDataKeyAndNothingIsKept() async throws {
        let phoneKeys = MockDataKeyStore()
        given(phoneKeys).dataKey().willReturn(DataKey())
        let padKeys = MockDataKeyStore()
        given(padKeys)
            .dataKey().willReturn(DataKey())
            .dataKey(identifiedBy: .any).willThrow(DataKeyError.missing)
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/PressureHistory.store")
        let pad = directory.appending(path: "Pad/PressureHistory.store")
        let reading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 1),
            source: .barometer
        )
        let expected = PressureHistoryError.wrongDataKey
        let expectedReadings: [PressureReading] = []
        var actual: PressureHistoryError?
        var actualReadings: [PressureReading] = [reading]
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let records = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { phoneKeys }
                let sut = Container.pressureHistoryFileStore(phone)
                try await sut.append([reading]).execute()
                return try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { padKeys }
                let sut = Container.pressureHistoryFileStore(pad)
                do {
                    try await sut.receive(records).execute()
                } catch {
                    actual = error as? PressureHistoryError
                }
                actualReadings = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(actualReadings == expectedReadings)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func markAllUnsyncedSendsEveryRecordAgain() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let readings = (1 ... 2).map { minute in
            PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: Double(minute) * 60),
                source: .barometer
            )
        }
        var sent: [PressureHistoryRecord] = []
        var actual: [PressureHistoryRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append(readings).execute()
                sent = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markSynced(sent).execute()

                try await sut.markAllUnsynced().execute()
                actual = try await sut.unsyncedRecords(limit: 10).execute()
            }
        }

        #expect(Set(actual) == Set(sent))
        #expect(sent.count == 2)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A store from before records were synced keeps its records unnamed; each takes a name as it
    // first goes out, and keeps it.
    @Test func aRecordKeptBeforeRecordsWereNamedIsNamedWhenItFirstGoesOut() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        var first: [PressureHistoryRecord] = []
        var second: [PressureHistoryRecord] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append([
                    PressureReading(
                        pressure: Measurement(value: 101.0, unit: .kilopascals),
                        timestamp: Date(timeIntervalSince1970: 1),
                        source: .barometer
                    ),
                    PressureReading(
                        pressure: Measurement(value: 101.0, unit: .kilopascals),
                        timestamp: Date(timeIntervalSince1970: 200 * 24 * 3_600),
                        source: .barometer
                    )
                ]).execute()
                // The first summed up, so the store holds a reading and a summary.
                _ = try await sut.compact(now: Date(timeIntervalSince1970: 200 * 24 * 3_600)).execute()
            }
            // Their names taken away, as a store kept before records had names holds them.
            do {
                let context = ModelContext(try ModelContainer(
                    for: SealedVersion.schema,
                    configurations: ModelConfiguration("PressureHistory", url: url, cloudKitDatabase: .none)
                ))
                for record in try context.fetch(FetchDescriptor<SealedVersion.SealedPressureReading>()) {
                    record.syncName = ""
                }
                for record in try context.fetch(FetchDescriptor<SealedVersion.SealedHourlyPressure>()) {
                    record.syncName = ""
                }
                try context.save()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                first = try await Container.pressureHistoryFileStore(url).unsyncedRecords(limit: 10).execute()
            }
            // Reopened, so the names were saved to the file rather than held in memory.
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                second = try await Container.pressureHistoryFileStore(url).unsyncedRecords(limit: 10).execute()
            }
        }
        let expectedKinds: [PressureHistoryRecord.Kind] = [.reading, .hourly]

        #expect(first.map(\.kind) == expectedKinds)
        #expect(first.allSatisfy { !$0.name.isEmpty })
        #expect(second.map(\.name) == first.map(\.name))
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func aStoreThatCannotBeOpenedThrowsCannotOpenStoreFromEachSyncCall() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        // A store under a plain file, which can't hold a directory: SwiftData can't create it.
        let blocker = directory.appending(path: "NotADirectory")
        let url = blocker.appending(path: "PressureHistory.store")
        let record = PressureHistoryRecord(name: "a", kind: .reading, hour: 0, keyIdentifier: Data(), sealed: Data())
        let expected = [PressureHistoryError](repeating: .cannotOpenStore, count: 4)
        var actual: [PressureHistoryError?] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("not a directory".utf8).write(to: blocker)
            await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                let calls: [any AsynchronousUnitOfWork<Void>] = [
                    sut.unsyncedRecords(limit: 1).map { _ in },
                    sut.markSynced([record]),
                    sut.receive([record]),
                    sut.markAllUnsynced()
                ]
                for call in calls {
                    do {
                        try await call.execute()
                        actual.append(nil)
                    } catch {
                        actual.append(error as? PressureHistoryError)
                    }
                }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

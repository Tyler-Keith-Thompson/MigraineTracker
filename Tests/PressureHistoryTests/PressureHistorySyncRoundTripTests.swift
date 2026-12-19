import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Mockable
import PressureHistory
import Testing

// What the sync calls leave in the store's file, read back by the store opened again, and how
// summaries share what goes out and what arrives. Each device is a file store in a directory of its
// own under the temporary directory, removed in a `defer` however the test ends, then checked gone;
// every device holds the same data key, through a mocked data key store. The crypto is real.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistorySyncRoundTripTests {
    @Test func whatIsSentReceivedAndSentAgainIsSavedToEachDevicesFile() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let phone = directory.appending(path: "Phone/PressureHistory.store")
        let pad = directory.appending(path: "Pad/PressureHistory.store")
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        let old = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 60),
            source: .barometer
        )
        let recent = PressureReading(pressure: Measurement(value: 101.0, unit: .kilopascals), timestamp: now, source: .barometer)
        let expectedEntries = [
            PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 0),
                mean: Measurement(value: 100.0, unit: .kilopascals),
                minimum: Measurement(value: 100.0, unit: .kilopascals),
                maximum: Measurement(value: 100.0, unit: .kilopascals),
                count: 1,
                source: .barometer,
                location: nil
            )),
            PressureHistoryEntry.reading(recent)
        ]
        let expectedHeld: [PressureHistoryRecord] = []
        var sent: [PressureHistoryRecord] = []
        var actualPhoneAfterMarking: [PressureHistoryRecord] = []
        var actualPadEntries: [PressureHistoryEntry] = []
        var actualPadUnsynced: [PressureHistoryRecord] = []
        var actualPadResent: [PressureHistoryRecord] = []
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
                try await sut.append([old, recent]).execute()
                _ = try await sut.compact(now: now).execute()
                sent = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markSynced(sent).execute()
            }
            try await store(phone) { sut in actualPhoneAfterMarking = try await sut.unsyncedRecords(limit: 10).execute() }
            try await store(pad) { sut in try await sut.receive(sent).execute() }
            try await store(pad) { sut in
                actualPadEntries = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                actualPadUnsynced = try await sut.unsyncedRecords(limit: 10).execute()
                try await sut.markAllUnsynced().execute()
            }
            // Sent again, as to another iCloud account: under the names the phone gave them.
            try await store(pad) { sut in actualPadResent = try await sut.unsyncedRecords(limit: 10).execute() }
        }

        #expect(sent.map(\.kind) == [.reading, .hourly])
        #expect(actualPhoneAfterMarking == expectedHeld)
        #expect(actualPadEntries == expectedEntries)
        #expect(actualPadUnsynced == expectedHeld)
        #expect(Set(actualPadResent.map(\.name)) == Set(sent.map(\.name)))
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    @Test func unsyncedRecordsFillsItsLimitWithReadingsThenSummaries() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let url = directory.appending(path: "PressureHistory.store")
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        // Three hours long past, each summed up, and one reading of now.
        let readings = [0, 1, 2].map { hour in
            PressureReading(
                pressure: Measurement(value: 100.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: Double(hour) * 3_600 + 60),
                source: .barometer
            )
        } + [PressureReading(pressure: Measurement(value: 101.0, unit: .kilopascals), timestamp: now, source: .barometer)]
        let expectedOne: [PressureHistoryRecord.Kind] = [.reading]
        let expectedThree: [PressureHistoryRecord.Kind] = [.reading, .hourly, .hourly]
        var actualOne: [PressureHistoryRecord.Kind] = []
        var actualThree: [PressureHistoryRecord.Kind] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(url)
                try await sut.append(readings).execute()
                _ = try await sut.compact(now: now).execute()

                actualOne = try await sut.unsyncedRecords(limit: 1).execute().map(\.kind)
                actualThree = try await sut.unsyncedRecords(limit: 3).execute().map(\.kind)
            }
        }

        #expect(actualOne == expectedOne)
        #expect(actualThree == expectedThree)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Two devices summed up the same hour; a third that receives both in one batch keeps the first.
    @Test func ofTwoSummariesOfOneHourInOneBatchTheFirstIsKept() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        let expected = [PressureHistoryEntry.hourly(HourlyPressure(
            start: Date(timeIntervalSince1970: 0),
            mean: Measurement(value: 100.0, unit: .kilopascals),
            minimum: Measurement(value: 100.0, unit: .kilopascals),
            maximum: Measurement(value: 100.0, unit: .kilopascals),
            count: 1,
            source: .barometer,
            location: nil
        ))]
        var actual: [PressureHistoryEntry] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            func summary(on device: String, kilopascals: Double) async throws -> [PressureHistoryRecord] {
                try await withTestContainer {
                    Container.pressureHistoryFileStore.useProduction()
                    Container.dataKeyStore.register { dataKeys }
                    let sut = Container.pressureHistoryFileStore(directory.appending(path: "\(device)/PressureHistory.store"))
                    try await sut.append([PressureReading(
                        pressure: Measurement(value: kilopascals, unit: .kilopascals),
                        timestamp: Date(timeIntervalSince1970: 60),
                        source: .barometer
                    )]).execute()
                    _ = try await sut.compact(now: now).execute()
                    return try await sut.unsyncedRecords(limit: 10).execute()
                }
            }
            let phone = try await summary(on: "Phone", kilopascals: 100.0)
            let pad = try await summary(on: "Pad", kilopascals: 102.0)

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Laptop/PressureHistory.store"))
                try await sut.receive(phone + pad).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // Only the barometer's readings are summed up, so the weather's in the hour count nothing twice.
    @Test func aSummaryOfAnHourHoldingOnlyTheWeathersReadingIsKept() async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let now = Date(timeIntervalSince1970: 200 * 24 * 3_600)
        let weather = PressureReading(
            pressure: Measurement(value: 101.5, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 0),
            source: .weather
        )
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
            let records = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Phone/PressureHistory.store"))
                try await sut.append([PressureReading(
                    pressure: Measurement(value: 100.0, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 60),
                    source: .barometer
                )]).execute()
                _ = try await sut.compact(now: now).execute()
                return try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Pad/PressureHistory.store"))
                try await sut.append([weather]).execute()
                try await sut.receive(records).execute()
                actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
            }
        }

        #expect(actual.count == expectedCount)
        #expect(actual.contains(expectedSummary))
        #expect(actual.contains(.reading(weather)))
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }
}

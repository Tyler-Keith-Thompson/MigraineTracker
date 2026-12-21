import Afluent
import BarometerService
import DependencyInjection
import EnvelopeEncryption
import Foundation
import Generators
import MigraineTrackerTestSupport
import Mockable
import PressureHistory
import PropertyBased
import Sampling
import Testing

// One barometer series from an iPhone and an iPad: of a minute both recorded, the iPhone's reading
// stands in reads, compaction and sync; a minute only the iPad recorded keeps the iPad's; and past
// 90 days an hour is one family's summary, the iPhone's when it recorded any of the hour. The store
// is the default, in memory, unless the test syncs two. Every compaction runs at the same `now`,
// 2026-12-15 15:12 UTC (1_797_349_920): hours before 1_789_570_800 are summed up. 1_797_339_960 starts
// a minute (14:26 UTC on 2026-12-15); 7_200 starts hour 2 since 1970, long summed up.
@Suite(.timeLimit(.minutes(1)))
struct PressureHistoryDeviceFamilyTests {
    @Test func ofAMinuteBothRecordedReadsGiveTheIPhonesAndAMinuteOnlyTheIPadRecordedGivesTheIPads() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_339_960)
            let iPadFirst = PressureReading(
                pressure: Measurement(value: 100.0, unit: .kilopascals),
                timestamp: minute.addingTimeInterval(10),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPad
            )
            let iPhone = PressureReading(
                pressure: Measurement(value: 101.3, unit: .kilopascals),
                timestamp: minute.addingTimeInterval(30),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )
            let iPadAlone = PressureReading(
                pressure: Measurement(value: 100.1, unit: .kilopascals),
                timestamp: minute.addingTimeInterval(70),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPad
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [iPhone, iPadAlone]
            let expectedEntries = expected.map(PressureHistoryEntry.reading)

            let sut = Container.pressureHistoryStore()
            try await sut.append([iPadFirst, iPhone, iPadAlone]).execute()
            let actual = try await sut.readings(in: interval).execute()
            let actualEntries = try await sut.entries(in: interval).execute()

            #expect(actual == expected)
            #expect(actualEntries == expectedEntries)
        }
    }

    // The interval starts after the iPhone's reading of the minute, which still displaces the iPad's
    // in it, as the read takes whole hours before it cuts the interval.
    @Test func anIPhoneReadingBeforeTheIntervalStillDisplacesTheIPadsOfItsMinute() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_339_960)
            let iPhone = PressureReading(
                pressure: Measurement(value: 101.3, unit: .kilopascals),
                timestamp: minute.addingTimeInterval(5),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )
            let iPad = PressureReading(
                pressure: Measurement(value: 100.0, unit: .kilopascals),
                timestamp: minute.addingTimeInterval(40),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPad
            )
            let interval = DateInterval(start: minute.addingTimeInterval(20), end: minute.addingTimeInterval(60))
            let expected: [PressureReading] = []

            let sut = Container.pressureHistoryStore()
            try await sut.append([iPhone, iPad]).execute()
            let actual = try await sut.readings(in: interval).execute()

            #expect(actual == expected)
        }
    }

    @Test func compactionKeepsTheIPhonesReadingOfAMinuteOverAnEarlierIPadsAndThenChangesNothing() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let minute = Date(timeIntervalSince1970: 1_797_339_960)
            let iPad = PressureReading(
                pressure: Measurement(value: 100.0, unit: .kilopascals),
                timestamp: minute,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPad
            )
            let iPhone = PressureReading(
                pressure: Measurement(value: 101.3, unit: .kilopascals),
                timestamp: minute.addingTimeInterval(59),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )
            let expectedFirst = PressureHistoryCompaction(thinnedReadings: 1, summarizedReadings: 0, summarizedHours: 0)
            let expectedSecond = PressureHistoryCompaction.unchanged
            let expected = [iPhone]

            let sut = Container.pressureHistoryStore()
            try await sut.append([iPad, iPhone]).execute()
            let actualFirst = try await sut.compact(now: now).execute()
            let actualSecond = try await sut.compact(now: now).execute()
            // Only the minute's kept reading is left, so a read gives it whatever the read prefers.
            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actualFirst == expectedFirst)
            #expect(actualSecond == expectedSecond)
            #expect(actual == expected)
        }
    }

    // Hour 2: the iPhone recorded minutes 0 and 1 at 100.0 kPa, the iPad minutes 1, 2 and 3 at 99.0.
    // The iPad's minute 1 is thinned, its 2 and 3 removed with it, and the hour is the iPhone's mean
    // of its two minutes.
    @Test func anHourBothRecordedIsSummedUpAsTheIPhonesAloneAndTheIPadsAreRemoved() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let iPhone = [0, 1].map { minute in
                PressureReading(
                    pressure: Measurement(value: 100.0, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 7_200 + Double(minute) * 60),
                    source: .barometer,
                    location: Coordinate(latitude: 39.74, longitude: -104.99),
                    deviceFamily: .iPhone
                )
            }
            let iPad = [1, 2, 3].map { minute in
                PressureReading(
                    pressure: Measurement(value: 99.0, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 7_200 + Double(minute) * 60 + 1),
                    source: .barometer,
                    location: Coordinate(latitude: 39.74, longitude: -104.99),
                    deviceFamily: .iPad
                )
            }
            let expectedChange = PressureHistoryCompaction(thinnedReadings: 3, summarizedReadings: 2, summarizedHours: 1)
            let expected = [PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 7_200),
                mean: Measurement(value: 100.0, unit: .kilopascals),
                minimum: Measurement(value: 100.0, unit: .kilopascals),
                maximum: Measurement(value: 100.0, unit: .kilopascals),
                count: 2,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            ))]

            let sut = Container.pressureHistoryStore()
            try await sut.append(iPad + iPhone).execute()
            let actualChange = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actualChange == expectedChange)
            #expect(actual == expected)
        }
    }

    @Test func anHourOnlyTheIPadRecordedIsSummedUpAsTheIPads() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let iPad = [0, 1].map { minute in
                PressureReading(
                    pressure: Measurement(value: 99.0 + Double(minute), unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 7_200 + Double(minute) * 60),
                    source: .barometer,
                    location: Coordinate(latitude: 39.74, longitude: -104.99),
                    deviceFamily: .iPad
                )
            }
            // The iPhone at the same place at the next hour's start, a fix that leaves the iPad's hour in.
            let fix = PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 10_800),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )
            let expected = [PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 7_200),
                mean: Measurement(value: 99.5, unit: .kilopascals),
                minimum: Measurement(value: 99.0, unit: .kilopascals),
                maximum: Measurement(value: 100.0, unit: .kilopascals),
                count: 2,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPad
            )), PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 10_800),
                mean: Measurement(value: 101.0, unit: .kilopascals),
                minimum: Measurement(value: 101.0, unit: .kilopascals),
                maximum: Measurement(value: 101.0, unit: .kilopascals),
                count: 1,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            ))]

            let sut = Container.pressureHistoryStore()
            try await sut.append(iPad + [fix]).execute()
            _ = try await sut.compact(now: now).execute()
            let actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    // The iPad's summary of hour 2 is kept first; an iPhone reading of the hour, synced late, then
    // stands in reads over the summary, and the next compaction sums the hour up as the iPhone's,
    // removing the iPad's summary.
    @Test func anIPadsSummaryGivesWayToTheIPhonesReadingOfItsHour() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let iPad = PressureReading(
                pressure: Measurement(value: 99.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 7_200),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPad
            )
            let iPhone = PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 7_260),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expectedBefore = [PressureHistoryEntry.reading(iPhone)]
            let expectedChange = PressureHistoryCompaction(
                thinnedReadings: 0,
                summarizedReadings: 1,
                summarizedHours: 1,
                displacedSummaries: 1
            )
            let expectedAfter = [PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 7_200),
                mean: Measurement(value: 101.0, unit: .kilopascals),
                minimum: Measurement(value: 101.0, unit: .kilopascals),
                maximum: Measurement(value: 101.0, unit: .kilopascals),
                count: 1,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            ))]

            let sut = Container.pressureHistoryStore()
            try await sut.append([iPad]).execute()
            _ = try await sut.compact(now: now).execute()
            try await sut.append([iPhone]).execute()
            let actualBefore = try await sut.entries(in: interval).execute()
            let actualChange = try await sut.compact(now: now).execute()
            let actualAfter = try await sut.entries(in: interval).execute()
            let actualAgain = try await sut.compact(now: now).execute()

            #expect(actualBefore == expectedBefore)
            #expect(actualChange == expectedChange)
            #expect(actualAfter == expectedAfter)
            // The iPad's summary was deleted, not hidden, so nothing is left to displace.
            #expect(actualAgain == .unchanged)
        }
    }

    // The iPhone's summary of hour 2 is kept first; the iPad's readings of the hour, synced late,
    // never show, and the next compaction removes them, leaving the summary as it was.
    @Test func anIPhonesSummaryHidesTheIPadsReadingsOfItsHourAndCompactionRemovesThem() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let iPhone = PressureReading(
                pressure: Measurement(value: 101.0, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 7_200),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )
            let iPad = [10, 20].map { minute in
                PressureReading(
                    pressure: Measurement(value: 99.0, unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 7_200 + Double(minute) * 60),
                    source: .barometer,
                    location: Coordinate(latitude: 39.74, longitude: -104.99),
                    deviceFamily: .iPad
                )
            }
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = [PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 7_200),
                mean: Measurement(value: 101.0, unit: .kilopascals),
                minimum: Measurement(value: 101.0, unit: .kilopascals),
                maximum: Measurement(value: 101.0, unit: .kilopascals),
                count: 1,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            ))]
            let expectedChange = PressureHistoryCompaction(thinnedReadings: 2, summarizedReadings: 0, summarizedHours: 0)

            let sut = Container.pressureHistoryStore()
            try await sut.append([iPhone]).execute()
            _ = try await sut.compact(now: now).execute()
            try await sut.append(iPad).execute()
            let actualBefore = try await sut.entries(in: interval).execute()
            let actualChange = try await sut.compact(now: now).execute()
            let actualAfter = try await sut.entries(in: interval).execute()
            let actualAgain = try await sut.compact(now: now).execute()

            #expect(actualBefore == expected)
            #expect(actualChange == expectedChange)
            #expect(actualAfter == expected)
            // The iPad's readings were deleted, not hidden, so nothing is left to thin.
            #expect(actualAgain == .unchanged)
        }
    }

    // Either device's reading of one minute arriving from the other, in either order: the iPhone's
    // stands on the receiving device, and compaction there keeps it.
    @Test(arguments: [true, false])
    func ofAMinuteEitherDeviceSentTheIPhonesStandsOnTheDeviceThatReceivesIt(iPhoneHere: Bool) async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let minute = Date(timeIntervalSince1970: 1_797_339_960)
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let iPhone = PressureReading(
            pressure: Measurement(value: 101.3, unit: .kilopascals),
            timestamp: minute.addingTimeInterval(30),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: .iPhone
        )
        let iPad = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: minute.addingTimeInterval(10),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: .iPad
        )
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected = [iPhone]
        var actualBefore: [PressureReading] = []
        var actualAfter: [PressureReading] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let records = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Sender/PressureHistory.store"))
                try await sut.append([iPhoneHere ? iPad : iPhone]).execute()
                return try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Receiver/PressureHistory.store"))
                try await sut.append([iPhoneHere ? iPhone : iPad]).execute()
                try await sut.receive(records).execute()
                actualBefore = try await sut.readings(in: interval).execute()
                _ = try await sut.compact(now: now).execute()
                actualAfter = try await sut.readings(in: interval).execute()
            }
        }

        #expect(actualBefore == expected)
        #expect(actualAfter == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // What one device holds of hour 2 here, and what of it arrives from another: a record of the
    // iPad's is passed over for any of the hour's barometer records here, one of the iPhone's only
    // for the iPhone's. A record kept shows in the hour's entries, or is the one compaction keeps.
    @Test(arguments: [
        // An iPhone summary meets an iPad summary here: kept, and it stands.
        (heldFamily: DeviceFamily.iPad, heldIsSummary: true, sentFamily: DeviceFamily.iPhone, sentIsSummary: true, sentKept: true),
        // An iPhone summary meets the iPad's readings here: kept.
        (.iPad, false, .iPhone, true, true),
        // An iPhone reading meets an iPad summary here: kept.
        (.iPad, true, .iPhone, false, true),
        // An iPad summary meets the iPhone's readings or summary here: passed over.
        (.iPhone, false, .iPad, true, false),
        (.iPhone, true, .iPad, true, false),
        // An iPad reading meets an iPhone summary here: passed over.
        (.iPhone, true, .iPad, false, false),
        // One family meeting itself goes as before families: passed over.
        (.iPad, true, .iPad, false, false),
        (.iPhone, true, .iPhone, true, false)
    ])
    func aRecordOfAnHourHeldHereIsPassedOverUnlessItIsTheIPhonesAndWhatIsHeldTheIPads(
        heldFamily: DeviceFamily,
        heldIsSummary: Bool,
        sentFamily: DeviceFamily,
        sentIsSummary: Bool,
        sentKept: Bool
    ) async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let held = PressureReading(
            pressure: Measurement(value: 99.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_200),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: heldFamily
        )
        let sent = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_260),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: sentFamily
        )
        // The iPhone at the same place at the next hour's start, a fix that leaves an iPad's entry
        // of hour 2 in; only hour 2's entries are compared.
        let fix = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 10_800),
            source: .barometer,
            location: Coordinate(latitude: 39.74, longitude: -104.99),
            deviceFamily: .iPhone
        )
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        // Whichever stands of the hour once compacted: its family's mean.
        let expected: Double = sentKept ? 101.0 : 99.0
        // Once the hour is summed up here, a record passed over leaves compaction nothing to do.
        let expectedCompaction: PressureHistoryCompaction? = heldIsSummary && !sentKept ? .unchanged : nil
        var actual: [Double] = []
        var actualCompaction: PressureHistoryCompaction?
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let records = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Sender/PressureHistory.store"))
                try await sut.append([sent]).execute()
                if sentIsSummary {
                    _ = try await sut.compact(now: now).execute()
                }
                return try await sut.unsyncedRecords(limit: 10).execute()
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Receiver/PressureHistory.store"))
                try await sut.append([held, fix]).execute()
                if heldIsSummary {
                    _ = try await sut.compact(now: now).execute()
                }
                try await sut.receive(records).execute()
                let compaction = try await sut.compact(now: now).execute()
                actualCompaction = heldIsSummary && !sentKept ? compaction : nil
                actual = try await sut.entries(in: interval).execute()
                    .filter { $0.timestamp < fix.timestamp }
                    .map { $0.reading.pressure.converted(to: .kilopascals).value }
            }
        }

        #expect(actual == [expected])
        #expect(actualCompaction == expectedCompaction)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // A summary of hour 2 that arrives damaged, so it doesn't open, counts as the iPad's: passed
    // over for the iPad's reading held here, kept in an hour holding nothing. Once kept, it counts
    // as the iPhone's, so the iPhone's reading of the hour that arrives next is passed over; while
    // only the iPad's reading is here, that reading is kept and stands.
    @Test(arguments: [true, false])
    func aDamagedSummaryArrivingCountsAsTheIPadsAndOnceKeptAsTheIPhones(iPadReadingHere: Bool) async throws {
        let dataKeys = MockDataKeyStore()
        given(dataKeys).dataKey().willReturn(DataKey())
        let directory = FileManager.default.temporaryDirectory.appending(path: "PressureHistoryTests-\(UUID().uuidString)")
        let now = Date(timeIntervalSince1970: 1_797_349_920)
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let summed = PressureReading(
            pressure: Measurement(value: 100.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_200),
            source: .barometer,
            location: home,
            deviceFamily: .iPhone
        )
        let iPadReading = PressureReading(
            pressure: Measurement(value: 99.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_260),
            source: .barometer,
            location: home,
            deviceFamily: .iPad
        )
        let iPhoneReading = PressureReading(
            pressure: Measurement(value: 101.0, unit: .kilopascals),
            timestamp: Date(timeIntervalSince1970: 7_320),
            source: .barometer,
            location: home,
            deviceFamily: .iPhone
        )
        let interval = DateInterval(start: .distantPast, end: .distantFuture)
        let expected: [Double] = iPadReadingHere ? [101.0] : []
        var actual: [Double] = []
        do {
            defer { try? FileManager.default.removeItem(at: directory) }
            let (damaged, reading) = try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Sender/PressureHistory.store"))
                try await sut.append([summed]).execute()
                _ = try await sut.compact(now: now).execute()
                let summary = try #require(try await sut.unsyncedRecords(limit: 10).execute().first { $0.kind == .hourly })
                var sealed = summary.sealed
                sealed[sealed.startIndex + 20] ^= 0x01
                let damaged = PressureHistoryRecord(
                    name: summary.name,
                    kind: summary.kind,
                    hour: summary.hour,
                    keyIdentifier: summary.keyIdentifier,
                    sealed: sealed
                )
                try await sut.append([iPhoneReading]).execute()
                let reading = try #require(try await sut.unsyncedRecords(limit: 10).execute().first { $0.kind == .reading })
                return (damaged, reading)
            }

            try await withTestContainer {
                Container.pressureHistoryFileStore.useProduction()
                Container.dataKeyStore.register { dataKeys }
                let sut = Container.pressureHistoryFileStore(directory.appending(path: "Receiver/PressureHistory.store"))
                if iPadReadingHere {
                    try await sut.append([iPadReading]).execute()
                }
                try await sut.receive([damaged]).execute()
                try await sut.receive([reading]).execute()
                actual = try await sut.entries(in: interval).execute()
                    .filter { $0.reading.deviceFamily == .iPhone }
                    .map { $0.reading.pressure.converted(to: .kilopascals).value }
            }
        }

        #expect(actual == expected)
        #expect(!FileManager.default.fileExists(atPath: directory.path))
    }

    // The iPhone read at home at 14:26 and nothing more; the iPad read once, `after` seconds later,
    // at `iPadLocation`. A read leaves it out only where both places are known and more than 2 km
    // apart: the iPhone's fix within the hour of it and its own location. With no location, or
    // with no fix of the iPhone's within the hour, it shows. Either way it is kept in the store.
    @Test(arguments: [
        (after: 60.0, iPadLocation: Optional(Coordinate(latitude: 39.74, longitude: -104.99)), shows: true),
        (3_600, Coordinate(latitude: 40.19, longitude: -104.99), false),
        (3_601, Coordinate(latitude: 40.19, longitude: -104.99), true),
        (-3_600, Coordinate(latitude: 40.19, longitude: -104.99), false),
        (-3_601, Coordinate(latitude: 40.19, longitude: -104.99), true),
        (60, Coordinate(latitude: 39.75, longitude: -104.98), true),
        (60, Coordinate(latitude: 40.19, longitude: -104.99), false),
        (60, nil, true)
    ])
    func anIPadsReadingIsLeftOutOnlyWhereTheIPhoneWasKnownToBeElsewhere(after: TimeInterval, iPadLocation: Coordinate?, shows: Bool) async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_339_960)
            let iPhone = PressureReading(
                pressure: Measurement(value: 101.3, unit: .kilopascals),
                timestamp: minute,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )
            let iPad = PressureReading(
                pressure: Measurement(value: 100.0, unit: .kilopascals),
                timestamp: minute.addingTimeInterval(after),
                source: .barometer,
                location: iPadLocation,
                deviceFamily: .iPad
            )
            let interval = DateInterval(start: .distantPast, end: .distantFuture)
            let expected = ([iPhone] + (shows ? [iPad] : [])).sorted { $0.timestamp < $1.timestamp }
            let expectedUnsynced = 2

            let sut = Container.pressureHistoryStore()
            try await sut.append([iPhone, iPad]).execute()
            let actual = try await sut.readings(in: interval).execute()
            let actualUnsynced = try await sut.unsyncedRecords(limit: 10).execute().count

            #expect(actual == expected)
            #expect(actualUnsynced == expectedUnsynced)
        }
    }

    // Neither device located: the iPhone read minutes 0 and 2, the iPad minutes 0, 1 and 3. The
    // iPhone's stand in minutes 0 and 2, and the iPad's fill 1 and 3.
    @Test func withNeitherDeviceLocatedTheIPadsReadingsFillTheMinutesTheIPhoneMissed() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_339_960)
            func reading(_ minutes: Double, _ family: DeviceFamily) -> PressureReading {
                PressureReading(
                    pressure: Measurement(value: family == .iPhone ? 101.3 : 100.0, unit: .kilopascals),
                    timestamp: minute.addingTimeInterval(minutes * 60 + 10),
                    source: .barometer,
                    deviceFamily: family
                )
            }
            let expected = [reading(0, .iPhone), reading(1, .iPad), reading(2, .iPhone), reading(3, .iPad)]

            let sut = Container.pressureHistoryStore()
            try await sut.append([reading(0, .iPad), reading(0, .iPhone), reading(1, .iPad), reading(2, .iPhone), reading(3, .iPad)]).execute()
            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    // A person with an iPad alone: every one of its readings is returned, located or not.
    @Test func anIPadOnlyHistoryReturnsEveryIPadReading() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_339_960)
            let expected = [Coordinate(latitude: 39.74, longitude: -104.99), nil, Coordinate(latitude: 39.66, longitude: -105.88)]
                .enumerated()
                .map { index, location in
                    PressureReading(
                        pressure: Measurement(value: 100.0, unit: .kilopascals),
                        timestamp: minute.addingTimeInterval(Double(index) * 60),
                        source: .barometer,
                        location: location,
                        deviceFamily: .iPad
                    )
                }

            let sut = Container.pressureHistoryStore()
            try await sut.append(expected).execute()
            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    // The iPhone read at home (39.74, -104.99) at 14:26; the iPad read 20 minutes later on Loveland
    // Pass (39.66, -105.88), 77 km west. Both places are known and apart, so no read returns it.
    @Test func anIPadReading77KilometersFromTheIPhonesFixWithinTheHourIsLeftOut() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_339_960)
            let iPhone = PressureReading(
                pressure: Measurement(value: 84.0, unit: .kilopascals),
                timestamp: minute,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )
            let iPad = PressureReading(
                pressure: Measurement(value: 64.0, unit: .kilopascals),
                timestamp: minute.addingTimeInterval(1_200),
                source: .barometer,
                location: Coordinate(latitude: 39.66, longitude: -105.88),
                deviceFamily: .iPad
            )
            let expected = [iPhone]

            let sut = Container.pressureHistoryStore()
            try await sut.append([iPhone, iPad]).execute()
            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    // The iPhone read at home at 14:26; the iPad read 20 minutes later with no location. Nothing
    // shows it was elsewhere, so it is returned.
    @Test func anUnlocatedIPadReadingBesideALocatedIPhoneFixIsKept() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let minute = Date(timeIntervalSince1970: 1_797_339_960)
            let iPhone = PressureReading(
                pressure: Measurement(value: 101.3, unit: .kilopascals),
                timestamp: minute,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )
            let iPad = PressureReading(
                pressure: Measurement(value: 100.0, unit: .kilopascals),
                timestamp: minute.addingTimeInterval(1_200),
                source: .barometer,
                deviceFamily: .iPad
            )
            let expected = [iPhone, iPad]

            let sut = Container.pressureHistoryStore()
            try await sut.append([iPhone, iPad]).execute()
            let actual = try await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()

            #expect(actual == expected)
        }
    }

    // Hour 2: the iPhone's one reading isn't a number, the iPad read minutes 1 and 2. Compaction
    // picks the hour's family from finite readings alone, so sums it up as the iPad's, and a read
    // returns that summary: the iPhone's damaged reading, which compaction leaves, displaces nothing.
    @Test func anIPhoneReadingThatIsNotANumberDoesNotHideTheIPadsSummaryOfItsHour() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let now = Date(timeIntervalSince1970: 1_797_349_920)
            let damaged = PressureReading(
                pressure: Measurement(value: .nan, unit: .kilopascals),
                timestamp: Date(timeIntervalSince1970: 7_200),
                source: .barometer,
                deviceFamily: .iPhone
            )
            let iPad = [1, 2].map { minute in
                PressureReading(
                    pressure: Measurement(value: 99.0 + Double(minute), unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: 7_200 + Double(minute) * 60),
                    source: .barometer,
                    deviceFamily: .iPad
                )
            }
            let expected = [PressureHistoryEntry.hourly(HourlyPressure(
                start: Date(timeIntervalSince1970: 7_200),
                mean: Measurement(value: 100.5, unit: .kilopascals),
                minimum: Measurement(value: 100.0, unit: .kilopascals),
                maximum: Measurement(value: 101.0, unit: .kilopascals),
                count: 2,
                source: .barometer,
                location: nil,
                deviceFamily: .iPad
            ))]

            let sut = Container.pressureHistoryStore()
            try await sut.append([damaged] + iPad).execute()
            _ = try await sut.compact(now: now).execute()
            // The iPad's entries alone, as the damaged reading never equals itself.
            let actual = try await sut.entries(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()
                .filter { $0.reading.deviceFamily == .iPad }

            #expect(actual == expected)
        }
    }

    // A read of a day pages by hours; an iPad's reading on Loveland Pass at a page's first minute
    // finds the iPhone's fix at home in the hour before it, which the page itself doesn't return,
    // so is left out.
    @Test func anIPadsReadingAtAPagesEdgeIsLeftOutByTheIPhonesFixBeforeIt() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_339_600)
            let iPhone = PressureReading(
                pressure: Measurement(value: 101.3, unit: .kilopascals),
                timestamp: hour.addingTimeInterval(-60),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )
            let iPad = PressureReading(
                pressure: Measurement(value: 100.0, unit: .kilopascals),
                timestamp: hour,
                source: .barometer,
                location: Coordinate(latitude: 39.66, longitude: -105.88),
                deviceFamily: .iPad
            )
            let expected: [PressureReading] = []

            let sut = Container.pressureHistoryStore()
            try await sut.append([iPhone, iPad]).execute()
            let actual = try await sut.readings(in: DateInterval(start: hour, duration: 3_599)).execute()

            #expect(actual == expected)
        }
    }

    // As above, the other way: an iPad's reading at a page's last second finds the iPhone's fix in
    // the hour after it.
    @Test func anIPadsReadingAtAPagesEndIsLeftOutByTheIPhonesFixAfterIt() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            let hour = Date(timeIntervalSince1970: 1_797_339_600)
            let iPad = PressureReading(
                pressure: Measurement(value: 100.0, unit: .kilopascals),
                timestamp: hour.addingTimeInterval(3_599),
                source: .barometer,
                location: Coordinate(latitude: 39.66, longitude: -105.88),
                deviceFamily: .iPad
            )
            let iPhone = PressureReading(
                pressure: Measurement(value: 101.3, unit: .kilopascals),
                timestamp: hour.addingTimeInterval(3_660),
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )
            let expected: [PressureReading] = []

            let sut = Container.pressureHistoryStore()
            try await sut.append([iPhone, iPad]).execute()
            let actual = try await sut.readings(in: DateInterval(start: hour, duration: 3_599)).execute()

            #expect(actual == expected)
        }
    }

    // A read across two pages returns each entry once, though each page looks at its neighbour's
    // hour: readings at the last minute of one page and the first of the next.
    @Test func aReadAcrossPagesReturnsEachEntryOnce() async throws {
        try await withTestContainer {
            Container.pressureHistoryStore.useProduction()
            // 2026-12-16 00:00 UTC. The first page starts at 23:00 the day before, the earliest
            // reading's hour, and ends at 22:00; the reading at 23:30 opens the second page, and the
            // first reads its hour too, as a neighbour.
            let midnight = Date(timeIntervalSince1970: 1_797_379_200)
            let readings = [-60.0, 0, 60, 84_600].map { seconds in
                PressureReading(
                    pressure: Measurement(value: 101.3, unit: .kilopascals),
                    timestamp: midnight.addingTimeInterval(seconds),
                    source: .barometer,
                    location: Coordinate(latitude: 39.74, longitude: -104.99),
                    deviceFamily: .iPhone
                )
            }
            let expected = readings

            let sut = Container.pressureHistoryStore()
            try await sut.append(readings).execute()
            let twoDays = DateInterval(start: midnight.addingTimeInterval(-86_400), end: midnight.addingTimeInterval(86_400))
            let actual = try await sut.readings(in: twoDays).execute()

            #expect(actual == expected)
        }
    }

    // A naive reference over random barometer readings of two families across three hours, each at
    // home, at a place 1.9 or 2.3 km north of it (in and out of the same place), 50 km away, or
    // nowhere known, appended in any order: the store gives back every reading but an iPad's whose
    // minute an iPhone reading shares, and an iPad's whose own location and the iPhone's nearest
    // located reading within the hour (the earlier of a tie) are both known and more than 2 km
    // apart; oldest first.
    @Test("Reads keep exactly the iPad's readings of minutes the iPhone missed, unless known to be elsewhere", .tags(.randomized))
    func readsMatchTheNaiveFamilyAndPlaceReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 60, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let start: TimeInterval = 1_797_339_960
            let places: [Coordinate?] = [
                Coordinate(latitude: 39.74, longitude: -104.99),
                Coordinate(latitude: 39.74 + 1.9 / 111.195, longitude: -104.99),
                Coordinate(latitude: 39.74 + 2.3 / 111.195, longitude: -104.99),
                Coordinate(latitude: 40.19, longitude: -104.99),
                nil
            ]
            let readings = (0 ..< generator.integer(in: 0 ... 16)).map { index in
                PressureReading(
                    pressure: Measurement(value: generator.uniform(in: 99 ..< 102), unit: .kilopascals),
                    timestamp: Date(timeIntervalSince1970: start + Double(generator.integer(in: 0 ... 180)) * 60 + Double(index % 60)),
                    source: .barometer,
                    location: places[generator.integer(in: 0 ... 4)],
                    deviceFamily: generator.bernoulli(0.5) ? .iPhone : .iPad
                )
            }
            func minute(_ reading: PressureReading) -> Int {
                Int(reading.timestamp.timeIntervalSince1970) / 60
            }
            func distance(_ first: Coordinate, _ second: Coordinate) -> Double {
                let toRadians = Double.pi / 180
                let latitudes = (first.latitude * toRadians, second.latitude * toRadians)
                let halfLatitude = (latitudes.1 - latitudes.0) / 2
                let halfLongitude = (second.longitude - first.longitude) * toRadians / 2
                let haversine = sin(halfLatitude) * sin(halfLatitude) + cos(latitudes.0) * cos(latitudes.1) * sin(halfLongitude) * sin(halfLongitude)
                return 2 * 6_371_008.8 * asin(haversine.squareRoot())
            }
            let iPhone = readings.filter { $0.deviceFamily == .iPhone }
            let iPhoneMinutes = Set(iPhone.map(minute))
            let fixes = iPhone.filter { $0.location != nil }
            func isKnownToBeElsewhere(_ reading: PressureReading) -> Bool {
                guard let location = reading.location else { return false }
                let gaps = fixes.map { abs($0.timestamp.timeIntervalSince(reading.timestamp)) }
                guard let nearestGap = gaps.min(), nearestGap <= 3_600 else { return false }
                let nearest = fixes.indices
                    .filter { gaps[$0] == nearestGap }
                    .min { fixes[$0].timestamp < fixes[$1].timestamp }
                guard let nearest, let fix = fixes[nearest].location else { return false }
                return distance(location, fix) > 2_000
            }
            let expected = readings
                .filter { $0.deviceFamily == .iPhone || (!iPhoneMinutes.contains(minute($0)) && !isKnownToBeElsewhere($0)) }
                .sorted { $0.timestamp < $1.timestamp }
            let shuffled = generator.shuffled(readings)

            let actual = await withTestContainer {
                Container.pressureHistoryStore.useProduction()
                let sut = Container.pressureHistoryStore()
                try? await sut.append(shuffled).execute()
                return (try? await sut.readings(in: DateInterval(start: .distantPast, end: .distantFuture)).execute()) ?? []
            }

            #expect(actual == expected, "seed \(seed)")
        }
    }
}

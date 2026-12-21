import BarometerService
import Foundation
import Generators
import MigraineTrackerTestSupport
import PressureHistory
import PressureUnits
import PropertyBased
import Sampling
import Testing
@testable import PressureTimelineModule

// A barometer reads the air at its height, so its line breaks where the place changes: home is
// 39.74, -104.99, where the iPhone reads 840 hPa; Loveland Pass, 39.66, -105.88, 77 km west, where
// it reads 640. Timestamps count from 2026-12-16 00:00 UTC, a whole number of days since the
// reference date the buckets are aligned to.
@Suite
struct PressureTimelinePlaceTests {
    // Minutes 0 to 2 at home, 3 and 4 on the pass: two segments, never joined across the drive.
    @Test func theLineBreaksWhereThePlaceChanges() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let pass = Coordinate(latitude: 39.66, longitude: -105.88)
        let entries = (0 ..< 5).map { minute in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: minute < 3 ? 840 : 640, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(minute) * 60),
                source: .barometer,
                location: minute < 3 ? home : pass,
                deviceFamily: .iPhone
            ))
        }
        func point(_ minute: Double, _ hectopascals: Double, _ place: Coordinate) -> PressureTimeline.Point {
            PressureTimeline.Point(
                time: midnight.addingTimeInterval(minute * 60),
                pressure: Measurement(value: hectopascals, unit: .hectopascals),
                place: place
            )
        }
        let expected = [
            PressureTimeline.Segment(points: [point(0, 840, home), point(1, 840, home), point(2, 840, home)], deviceFamily: .iPhone),
            PressureTimeline.Segment(points: [point(3, 640, pass), point(4, 640, pass)], deviceFamily: .iPhone)
        ]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments == expected)
    }

    // Two adjacent minutes, the second `kilometers` north: one segment within 2 km, two past it.
    // A reading with no location takes the place of the iPhone's other within the hour, so stays
    // joined; with neither located, the two are one unknown place, and joined too.
    @Test(arguments: [
        (kilometers: Optional(1.9), firstLocated: true, expected: 1),
        (2.1, true, 2),
        (nil, true, 1),
        (nil, false, 1)
    ])
    func adjacentMinutesJoinWithinTwoKilometers(kilometers: Double?, firstLocated: Bool, expected: Int) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 840, unit: .hectopascals),
                timestamp: midnight,
                source: .barometer,
                location: firstLocated ? home : nil,
                deviceFamily: .iPhone
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 839, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(60),
                source: .barometer,
                location: kilometers.map { Coordinate(latitude: 39.74 + $0 / 111.195_08, longitude: -104.99) },
                deviceFamily: .iPhone
            ))
        ]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments.count == expected)
    }

    // A stationary person: the iPhone reads at home, located, on minutes 0 to 4 and 185 to 189, and
    // the watch, unlocated, on every minute between. The watch's minutes from 65 to 124 are more
    // than an hour from every fix, so have no place; an unknown place never breaks the line, so it
    // is one segment, its points' places home, unknown, then home again.
    @Test func anUnlocatedWatchBesideALocatedIPhoneNeverBreaksTheLine() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let entries = (0 ..< 190).map { minute in
            let isTheIPhones = minute < 5 || minute >= 185
            return PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 840 - Double(minute) / 60, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(minute) * 60),
                source: .barometer,
                location: isTheIPhones ? home : nil,
                deviceFamily: .iPhone
            ))
        }
        let expectedPlaces: [[Coordinate?]] = [(0 ..< 190).map { minute in (65 ..< 125).contains(minute) ? nil : home }]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments.map { $0.points.map(\.place) } == expectedPlaces)
    }

    // The moment at 03:00 holds the watch's unlocated reading, more than an hour from the iPhone's
    // fix at home at 00:00: its change from that fix's 843 is measured all the same.
    @Test func aMomentsBarometerChangeIsMeasuredFromAKnownPlaceToAnUnknownOne() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 843, unit: .hectopascals),
                timestamp: midnight,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 840, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(3 * 3_600),
                source: .barometer,
                deviceFamily: .iPhone
            ))
        ]
        let weather = (0 ... 3).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let timelines = [
            PressureTimeline(entries: weather, source: .weather, unit: .hectopascals),
            PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)
        ]
        let expected = -3.0

        let sut = PressureMoments(timelines: timelines, migraines: [])
        let moment = try #require(sut.moment(at: midnight.addingTimeInterval(3 * 3_600)))
        let barometer = try #require(moment.readings.first { $0.source == .barometer })

        #expect(barometer.threeHourChange?.converted(to: .hectopascals).value == expected)
    }

    @Test func theWeathersLineHasNoPlaceAndNeverBreaksForOne() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [Coordinate(latitude: 39.74, longitude: -104.99), Coordinate(latitude: 39.66, longitude: -105.88)]
            .enumerated()
            .map { hour, location in
                PressureHistoryEntry.reading(PressureReading(
                    pressure: Measurement(value: 1_015, unit: .hectopascals),
                    timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                    source: .weather,
                    location: location
                ))
            }
        let expectedPlaces: [[Coordinate?]] = [[nil, nil]]

        let sut = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)

        #expect(sut.segments.map { $0.points.map(\.place) } == expectedPlaces)
    }

    // At 00:00 the iPhone read 843 hPa at home; at 03:00, 840 at `kilometers` north. The moment's
    // change is from the same place alone.
    @Test(arguments: [(kilometers: 1.0, expected: Optional(-3.0)), (kilometers: 77.0, expected: nil)])
    func aMomentsBarometerChangeIsMeasuredFromTheSamePlaceAlone(kilometers: Double, expected: Double?) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 843, unit: .hectopascals),
                timestamp: midnight,
                source: .barometer,
                location: Coordinate(latitude: 39.74, longitude: -104.99),
                deviceFamily: .iPhone
            )),
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 840, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(3 * 3_600),
                source: .barometer,
                location: Coordinate(latitude: 39.74 + kilometers / 111.195_08, longitude: -104.99),
                deviceFamily: .iPhone
            ))
        ]
        let weather = (0 ... 3).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let timelines = [
            PressureTimeline(entries: weather, source: .weather, unit: .hectopascals),
            PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)
        ]

        let sut = PressureMoments(timelines: timelines, migraines: [])
        let moment = try #require(sut.moment(at: midnight.addingTimeInterval(3 * 3_600)))
        let barometer = try #require(moment.readings.first { $0.source == .barometer })

        #expect(barometer.threeHourChange?.converted(to: .hectopascals).value == expected)
    }

    // A point stands where its earliest reading was taken, whatever order the readings come in:
    // at 00:00:10 at home, at 00:00:50 on the pass.
    @Test func aPointsPlaceIsItsEarliestReadings() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let pass = Coordinate(latitude: 39.66, longitude: -105.88)
        let entries = [(50.0, pass), (10.0, home)].map { seconds, location in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 840, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(seconds),
                source: .barometer,
                location: location,
                deviceFamily: .iPhone
            ))
        }
        let expected: [Coordinate?] = [home]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments.flatMap(\.points).map(\.place) == expected)
    }

    // The moment at 03:00 holds the iPhone at home at 03:00 and on the pass at 03:30: its place is
    // its earliest point's, home, so its change from home's 843 at 00:00 is measured.
    @Test func aMomentsPlaceIsItsEarliestPoints() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let home = Coordinate(latitude: 39.74, longitude: -104.99)
        let pass = Coordinate(latitude: 39.66, longitude: -105.88)
        let entries = [(0.0, 843.0, home), (3 * 3_600, 840, home), (3 * 3_600 + 1_800, 640, pass)].map { seconds, hectopascals, location in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: hectopascals, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(seconds),
                source: .barometer,
                location: location,
                deviceFamily: .iPhone
            ))
        }
        let weather = (0 ... 4).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_015, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let timelines = [
            PressureTimeline(entries: weather, source: .weather, unit: .hectopascals),
            PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)
        ]
        // The moment's mean is both points', 740; less 843 three hours before.
        let expected = -103.0

        let sut = PressureMoments(timelines: timelines, migraines: [])
        let moment = try #require(sut.moment(at: midnight.addingTimeInterval(3 * 3_600)))
        let barometer = try #require(moment.readings.first { $0.source == .barometer })

        #expect(barometer.threeHourChange?.converted(to: .hectopascals).value == expected)
    }

    // A naive reference over random iPhone readings in 30 minutes at random places (home, 1.9 or
    // 2.3 km north, the pass, unknown): each minute's point takes the place of its earliest reading,
    // or for one without a location the nearest located reading within the hour (the earlier of a
    // tie), and two adjacent minutes join unless both places are known and more than 2 km apart.
    @Test("The barometer's segments break at a change of place, as a naive reference does", .tags(.randomized))
    func segmentsMatchTheNaivePlaceReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let midnight = 1_797_379_200
            let locations: [Coordinate?] = [
                Coordinate(latitude: 39.74, longitude: -104.99),
                Coordinate(latitude: 39.74 + 1.9 / 111.195, longitude: -104.99),
                Coordinate(latitude: 39.74 + 2.3 / 111.195, longitude: -104.99),
                Coordinate(latitude: 39.66, longitude: -105.88),
                nil
            ]
            let readings = (0 ..< generator.integer(in: 0 ... 30)).map { index in
                PressureReading(
                    pressure: Measurement(value: Double(generator.integer(in: 630 ... 850)), unit: .hectopascals),
                    timestamp: Date(timeIntervalSince1970: Double(midnight + generator.integer(in: 0 ... 29) * 60 + index % 60)),
                    source: .barometer,
                    location: locations[generator.integer(in: 0 ... 4)],
                    deviceFamily: .iPhone
                )
            }
            func meters(_ first: Coordinate, _ second: Coordinate) -> Double {
                let toRadians = Double.pi / 180
                let halfLatitude = (second.latitude - first.latitude) * toRadians / 2
                let halfLongitude = (second.longitude - first.longitude) * toRadians / 2
                let haversine = sin(halfLatitude) * sin(halfLatitude)
                    + cos(first.latitude * toRadians) * cos(second.latitude * toRadians) * sin(halfLongitude) * sin(halfLongitude)
                return 2 * 6_371_008.8 * asin(haversine.squareRoot())
            }
            func place(of reading: PressureReading) -> Coordinate? {
                if let location = reading.location { return location }
                let fixes = readings.filter { $0.location != nil }
                let gaps = fixes.map { abs($0.timestamp.timeIntervalSince(reading.timestamp)) }
                guard let nearest = gaps.min(), nearest <= 3_600 else { return nil }
                return fixes.indices.filter { gaps[$0] == nearest }.min { fixes[$0].timestamp < fixes[$1].timestamp }.flatMap { fixes[$0].location }
            }
            func minute(_ reading: PressureReading) -> Int {
                Int(reading.timestamp.timeIntervalSince1970) / 60
            }
            var expected: [[Int]] = []
            var previous: (minute: Int, place: Coordinate?)?
            for bucket in Set(readings.map(minute)).sorted() {
                let earliest = readings.filter { minute($0) == bucket }.min { $0.timestamp < $1.timestamp }
                let here = earliest.flatMap(place(of:))
                let joins: Bool = if let previous, previous.minute == bucket - 1 {
                    if let first = previous.place, let second = here {
                        meters(first, second) <= 2_000
                    } else {
                        true
                    }
                } else {
                    false
                }
                if joins {
                    expected[expected.count - 1].append(bucket)
                } else {
                    expected.append([bucket])
                }
                previous = (bucket, here)
            }

            let sut = PressureTimeline(
                entries: generator.shuffled(readings).map(PressureHistoryEntry.reading),
                source: .barometer,
                unit: .hectopascals
            )

            let actual = sut.segments.map { $0.points.map { Int($0.time.timeIntervalSince1970) / 60 } }
            #expect(actual == expected, "seed \(seed)")
        }
    }
}

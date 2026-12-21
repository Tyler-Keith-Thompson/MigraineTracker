import BarometerService
import Foundation
import PressureHistory
import PressureUnits
import Testing
@testable import PressureTimelineModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole number of days since the reference date the
// buckets are aligned to, so the buckets readings fall in are easy to see.
@Suite
struct PressureTimelineTests {
    @Test func hourlyWeatherReadingsMakeOnePointAnHourInOneSegment() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let pressures = [1_012.4, 1_012.6, 1_014.0, 1_013.5]
        let entries = pressures.enumerated().map { hour, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let expected = [
            PressureTimeline.Segment(points: pressures.enumerated().map { hour, pressure in
                PressureTimeline.Point(
                    time: midnight.addingTimeInterval(Double(hour) * 3_600),
                    pressure: Measurement(value: pressure, unit: .hectopascals)
                )
            })
        ]
        let expectedWidth: TimeInterval = 3_600

        let sut = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)

        #expect(sut.segments == expected)
        #expect(sut.bucketWidth == expectedWidth)
    }

    @Test func aBucketsPointIsTheMeanOfItsReadingsAtTheBucketsStart() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [1_000.0, 1_002, 1_007].enumerated().map { second, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(second) * 20 + 5),
                source: .barometer
            ))
        }
        let expected = [PressureTimeline.Segment(
            points: [PressureTimeline.Point(time: midnight, pressure: Measurement(value: 1_003, unit: .hectopascals))],
            deviceFamily: .iPhone
        )]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments == expected)
    }

    @Test func pressuresAreConvertedToTheUnitBeforeTheyAreAveraged() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 29.90, unit: .inchesOfMercury), timestamp: midnight, source: .weather)
            ),
            PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_013.25, unit: .hectopascals), timestamp: midnight + 60, source: .weather)
            )
        ]
        let expectedUnit = UnitPressure.inchesOfMercury
        let expectedValue = (29.90 + Measurement(value: 1_013.25, unit: UnitPressure.hectopascals).converted(to: .inchesOfMercury).value) / 2

        let sut = PressureTimeline(entries: entries, source: .weather, unit: .inchesOfMercury)

        let actual = try #require(sut.segments.first?.points.first?.pressure)
        #expect(actual.unit == expectedUnit)
        #expect(abs(actual.value - expectedValue) < 1e-12)
    }

    @Test func anEmptyBucketBetweenTwoPointsBreaksTheLine() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0, 1, 3, 4, 6].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000 + Double(hour), unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let expected: [[Date]] = [[0, 1], [3, 4], [6]].map { hours in hours.map { midnight.addingTimeInterval(Double($0) * 3_600) } }

        let sut = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)

        #expect(sut.segments.map { $0.points.map(\.time) } == expected)
    }

    @Test func pointsRunOldestFirstWhateverOrderTheEntriesCameIn() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [2, 0, 1].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000 + Double(hour), unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let expected = [1_000.0, 1_001, 1_002]

        let sut = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)

        #expect(sut.segments.flatMap(\.points).map(\.pressure.value) == expected)
    }

    // A minute is the barometer's bucket here: the last instant before a minute's end and the
    // minute's first fall in two adjacent buckets, one line.
    @Test func aReadingOnABucketsStartFallsInThatBucketAndOneJustBeforeInTheOneBefore() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: midnight + 59.5, source: .barometer)
            ),
            PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_002, unit: .hectopascals), timestamp: midnight + 60, source: .barometer)
            )
        ]
        let expected = [[midnight, midnight + 60]]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments.map { $0.points.map(\.time) } == expected)
    }

    // Three readings summed up at 1000 hPa and one reading at 1004 hPa in the same minute: the hour
    // weighs three times what the reading does.
    @Test func anHourTheHistorySummedUpCountsAsManyTimesAsItsReadings() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.hourly(HourlyPressure(
                start: midnight,
                mean: Measurement(value: 1_000, unit: .hectopascals),
                minimum: Measurement(value: 999, unit: .hectopascals),
                maximum: Measurement(value: 1_001, unit: .hectopascals),
                count: 3,
                source: .barometer,
                location: nil
            )),
            PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_004, unit: .hectopascals), timestamp: midnight + 30, source: .barometer)
            )
        ]
        let expected = [1_001.0]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments.flatMap(\.points).map(\.pressure.value) == expected)
    }

    // A count past 60 is held to the hour's 60 minutes: 60 × 1000 and one reading at 1061 make 1001.
    @Test func anHoursCountPast60CountsAs60() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.hourly(HourlyPressure(
                start: midnight,
                mean: Measurement(value: 1_000, unit: .hectopascals),
                minimum: Measurement(value: 1_000, unit: .hectopascals),
                maximum: Measurement(value: 1_000, unit: .hectopascals),
                count: 100,
                source: .barometer,
                location: nil
            )),
            PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_061, unit: .hectopascals), timestamp: midnight + 30, source: .barometer)
            )
        ]
        let expected = [1_001.0]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments.flatMap(\.points).map(\.pressure.value) == expected)
    }

    @Test(arguments: [0, -3])
    func anHourThatStandsForNoReadingDoesNotCount(_ count: Int) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.hourly(HourlyPressure(
                start: midnight,
                mean: Measurement(value: 900, unit: .hectopascals),
                minimum: Measurement(value: 900, unit: .hectopascals),
                maximum: Measurement(value: 900, unit: .hectopascals),
                count: count,
                source: .barometer,
                location: nil
            )),
            PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_004, unit: .hectopascals), timestamp: midnight + 30, source: .barometer)
            )
        ]
        let expected = [1_004.0]

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments.flatMap(\.points).map(\.pressure.value) == expected)
    }

    @Test func entriesFromTheOtherSourceDoNotCount() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: midnight, source: .weather)
            ),
            PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 990, unit: .hectopascals), timestamp: midnight + 10, source: .barometer)
            ),
            PressureHistoryEntry.hourly(HourlyPressure(
                start: midnight,
                mean: Measurement(value: 980, unit: .hectopascals),
                minimum: Measurement(value: 980, unit: .hectopascals),
                maximum: Measurement(value: 980, unit: .hectopascals),
                count: 5,
                source: .barometer,
                location: nil
            ))
        ]
        let expected = [1_010.0]

        let sut = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)

        #expect(sut.segments.flatMap(\.points).map(\.pressure.value) == expected)
    }

    @Test(arguments: [PressureSource.weather, .barometer])
    func noEntriesMakeNoSegmentsAndNoRangeAndTheSourcesOwnWidth(_ source: PressureSource) {
        let expectedWidth: TimeInterval = source == .weather ? 3_600 : 60

        let sut = PressureTimeline(entries: [PressureHistoryEntry](), source: source, unit: .inchesOfMercury)

        #expect(sut.segments.isEmpty)
        #expect(sut.pressureRange == nil)
        #expect(sut.bucketWidth == expectedWidth)
        #expect(sut.source == source)
        #expect(sut.unit == .inchesOfMercury)
    }

    @Test func oneReadingMakesOnePointAtItsBucketsStart() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(
            PressureReading(pressure: Measurement(value: 1_005, unit: .hectopascals), timestamp: midnight + 7_342, source: .barometer)
        )]
        let expected = [PressureTimeline.Segment(
            points: [PressureTimeline.Point(time: midnight + 7_320, pressure: Measurement(value: 1_005, unit: .hectopascals))],
            deviceFamily: .iPhone
        )]
        let expectedRange = Measurement(value: 1_005, unit: UnitPressure.hectopascals) ... Measurement(value: 1_005, unit: UnitPressure.hectopascals)

        let sut = PressureTimeline(entries: entries, source: .barometer, unit: .hectopascals)

        #expect(sut.segments == expected)
        #expect(sut.pressureRange == expectedRange)
    }

    @Test func theRangeRunsFromTheLowestPointToTheHighest() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [1_004.0, 998, 1_012, 1_001].enumerated().map { hour, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let expected = Measurement(value: 998, unit: UnitPressure.hectopascals) ... Measurement(value: 1_012, unit: UnitPressure.hectopascals)

        let sut = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)

        #expect(sut.pressureRange == expected)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity, 0, -5, 2_000, 2_500])
    func aDamagedPressureDoesNotCount(_ damaged: Double) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: damaged, unit: .hectopascals), timestamp: midnight, source: .weather)
            ),
            PressureHistoryEntry.reading(
                PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: midnight + 60, source: .weather)
            ),
            PressureHistoryEntry.hourly(HourlyPressure(
                start: midnight + 3 * 3_600,
                mean: Measurement(value: damaged, unit: .hectopascals),
                minimum: Measurement(value: damaged, unit: .hectopascals),
                maximum: Measurement(value: damaged, unit: .hectopascals),
                count: 5,
                source: .weather,
                location: nil
            ))
        ]
        let expected = [PressureTimeline.Segment(
            points: [PressureTimeline.Point(time: midnight, pressure: Measurement(value: 1_010, unit: .hectopascals))]
        )]

        let sut = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)

        #expect(sut.segments == expected)
    }

    @Test(arguments: [0.001, 1_999.9])
    func aPressureJustInsideTheBoundsCounts(_ pressure: Double) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(
            PressureReading(pressure: Measurement(value: pressure, unit: .hectopascals), timestamp: midnight, source: .weather)
        )]
        let expected = [pressure]

        let sut = PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)

        #expect(sut.segments.flatMap(\.points).map(\.pressure.value) == expected)
    }

    // From the first bucket to the last, both included: 500 fit, 501 take the next width. The spans
    // are 499 and 500 minutes, a day, none, 499 and 500 hours, 31 days, and 499, 499.5, 500, 998,
    // 999 and 1000 days; 499.5 days from midnight still end in the 500th day, and 999 in the 500th
    // pair of days, since midnight starts a pair.
    @Test(arguments: [
        (PressureSource.barometer, TimeInterval(29_940), TimeInterval(60)),
        (PressureSource.barometer, TimeInterval(30_000), TimeInterval(120)),
        (PressureSource.barometer, TimeInterval(86_400), TimeInterval(300)),
        (PressureSource.weather, TimeInterval(0), TimeInterval(3_600)),
        (PressureSource.weather, TimeInterval(1_796_400), TimeInterval(3_600)),
        (PressureSource.weather, TimeInterval(1_800_000), TimeInterval(7_200)),
        (PressureSource.weather, TimeInterval(2_678_400), TimeInterval(7_200)),
        (PressureSource.weather, TimeInterval(43_113_600), TimeInterval(86_400)),
        (PressureSource.weather, TimeInterval(43_156_800), TimeInterval(86_400)),
        (PressureSource.weather, TimeInterval(43_200_000), TimeInterval(172_800)),
        (PressureSource.weather, TimeInterval(86_227_200), TimeInterval(172_800)),
        (PressureSource.weather, TimeInterval(86_313_600), TimeInterval(172_800)),
        (PressureSource.weather, TimeInterval(86_400_000), TimeInterval(259_200))
    ])
    func theWidthIsTheShortestThatKeepsTheLineTo500Points(_ source: PressureSource, span: TimeInterval, expected: TimeInterval) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [midnight, midnight + span].map { time in
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: time, source: source))
        }

        let sut = PressureTimeline(entries: entries, source: source, unit: .hectopascals)

        #expect(sut.bucketWidth == expected)
    }

    // A span inside one day of buckets that straddles two: 23 hours from 12:00 reaches 11:00 the
    // next day, two buckets of a day where a span from midnight would be one.
    @Test func bucketsAreCountedFromTheBucketHoldingTheEarliestEntryToTheOneHoldingTheLatest() {
        let noon = Date(timeIntervalSince1970: 1_797_379_200 + 43_200)
        let expected = 2

        let actual = PressureTimeline.bucketCount(from: noon, to: noon + 82_800, width: 86_400)

        #expect(actual == expected)
    }

    @Test func aWeekOfHourlyWeatherIs168PointsAndAMonthIsOneEveryTwoHours() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let month = (0 ..< 31 * 24).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_000 + Double(hour % 7), unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let expectedWeek = 168
        let expectedMonth = 372

        let week = PressureTimeline(entries: month.prefix(168), source: .weather, unit: .hectopascals)
        let sut = PressureTimeline(entries: month, source: .weather, unit: .hectopascals)

        #expect(week.segments.flatMap(\.points).count == expectedWeek)
        #expect(sut.segments.flatMap(\.points).count == expectedMonth)
        #expect(sut.segments.count == 1)
    }
}

import BarometerService
import Foundation
import PressureHistory
import PressureUnits
import Testing
@testable import PressureTimelineModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole number of days since the reference date the
// buckets are aligned to, so the moments dates fall in are easy to see.
@Suite
struct PressureMomentsTests {
    @Test func aMomentIsTheWidestTimelinesBucketWithEachSourcesMeanInIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let weather = [1_012.0, 1_013].enumerated().map { hour, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let barometer = [1_001.0, 1_002, 1_006].enumerated().map { minute, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight + 3_600 + Double(minute) * 60,
                source: .barometer
            ))
        }
        let timelines = [
            PressureTimeline(entries: weather + barometer, source: .weather, unit: .hectopascals),
            PressureTimeline(entries: weather + barometer, source: .barometer, unit: .hectopascals)
        ]
        let moments = PressureMoments(timelines: timelines, migraines: [])
        let expectedWidth: TimeInterval = 3_600
        let expectedInterval = DateInterval(start: midnight + 3_600, duration: 3_600)
        let expectedPressures = [Measurement(value: 1_013, unit: UnitPressure.hectopascals), Measurement(value: 1_003, unit: .hectopascals)]
        let expectedSources: [PressureSource] = [.weather, .barometer]

        let actual = try #require(moments.moment(at: midnight + 3_600 + 1_799))

        #expect(moments.width == expectedWidth)
        #expect(actual.interval == expectedInterval)
        #expect(actual.readings.map(\.pressure) == expectedPressures)
        #expect(actual.readings.map(\.source) == expectedSources)
    }

    @Test func theChangeIsThePressureLessTheOneThreeHoursEarlier() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [1_010.0, 1_011, 1_012, 1_014.5].enumerated().map { hour, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)], migraines: [])
        let expectedChange = Measurement(value: 4.5, unit: UnitPressure.hectopascals)

        let actual = try #require(moments.moment(at: midnight + 3 * 3_600))

        #expect(actual.readings.first?.threeHourChange == expectedChange)
    }

    @Test func thereIsNoChangeWithoutAPointThreeHoursEarlierOrWithoutOneNow() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0, 1, 2, 5].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010 + Double(hour), unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)], migraines: [])

        let noEarlier = try #require(moments.moment(at: midnight + 2 * 3_600))
        let noneNow = try #require(moments.moment(at: midnight + 4 * 3_600))
        let earlierInGap = try #require(moments.moment(at: midnight + 5 * 3_600))

        #expect(noEarlier.readings.first?.pressure != nil)
        #expect(noEarlier.readings.first?.threeHourChange == nil)
        #expect(noneNow.readings.first?.pressure == nil)
        #expect(noneNow.readings.first?.threeHourChange == nil)
        #expect(earlierInGap.readings.first?.threeHourChange == Measurement(value: 3, unit: UnitPressure.hectopascals))
    }

    @Test func aMomentLongerThanThreeHoursHasNoChange() throws {
        // 2,000 hours of the weather take buckets of 6 hours to stay within 500 points, so the
        // moment three hours before 6:00 is the one holding 6:00 itself.
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0, 6, 1_999].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)], migraines: [])
        let expectedWidth: TimeInterval = 6 * 3_600

        let actual = try #require(moments.moment(at: midnight + 6 * 3_600))

        #expect(moments.width == expectedWidth)
        #expect(actual.readings.first?.pressure != nil)
        #expect(actual.readings.first?.threeHourChange == nil)
    }

    @Test func aMomentOfExactlyThreeHoursHasAChange() throws {
        // 1,002 hours of the weather take buckets of 3 hours: at 2 they would make 501 points.
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0, 3, 1_001].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010 + Double(hour % 7), unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)], migraines: [])
        let expectedWidth: TimeInterval = 3 * 3_600
        let expectedChange = Measurement(value: 3, unit: UnitPressure.hectopascals)

        let actual = try #require(moments.moment(at: midnight + 3 * 3_600))

        #expect(moments.width == expectedWidth)
        #expect(actual.readings.first?.threeHourChange == expectedChange)
    }

    @Test func aDateAtAMomentsEndFallsInTheNextAndOneJustBeforeItInThatMoment() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 3).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)], migraines: [])
        let expectedAtEnd = midnight + 3_600
        let expectedJustBefore = midnight

        let atEnd = moments.moment(at: midnight + 3_600)
        let justBefore = moments.moment(at: (midnight + 3_600).addingTimeInterval(-0.001))

        #expect(atEnd?.interval.start == expectedAtEnd)
        #expect(justBefore?.interval.start == expectedJustBefore)
    }

    @Test func aDateOutsideTheMomentsTakesTheNearestEnd() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 3).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)], migraines: [])
        let expectedSpan = DateInterval(start: midnight, end: midnight + 3 * 3_600)
        let expectedFirst = midnight
        let expectedLast = midnight + 2 * 3_600

        let before = moments.moment(at: .distantPast)
        let atSpanEnd = moments.moment(at: midnight + 3 * 3_600)
        let after = moments.moment(at: .distantFuture)

        #expect(moments.span == expectedSpan)
        #expect(before?.interval.start == expectedFirst)
        #expect(atSpanEnd?.interval.start == expectedLast)
        #expect(after?.interval.start == expectedLast)
    }

    @Test func withNoPointThereAreNoMomentsEvenWithMigraines() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let timelines = [
            PressureTimeline(entries: [], source: .weather, unit: .hectopascals),
            PressureTimeline(entries: [], source: .barometer, unit: .hectopascals)
        ]

        let sut = PressureMoments(timelines: timelines, migraines: [midnight])

        #expect(sut.width == nil)
        #expect(sut.span == nil)
        #expect(sut.moment(at: midnight) == nil)
    }

    @Test func oneBucketMakesOneMomentWhateverTheDate() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_010, unit: .hectopascals),
            timestamp: midnight + 600,
            source: .weather
        ))]
        let moments = PressureMoments(timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)], migraines: [])
        let expected = DateInterval(start: midnight, duration: 3_600)

        let starts = [Date.distantPast, midnight, midnight + 3_599, .distantFuture].map { moments.moment(at: $0)?.interval }

        #expect(moments.span == expected)
        #expect(starts == [expected, expected, expected, expected])
    }

    @Test func aTimelineWithNoPointLeavesTheWidthToTheOthersAndReadsNothing() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let barometer = (0 ..< 3).map { minute in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_001, unit: .hectopascals),
                timestamp: midnight + Double(minute) * 60,
                source: .barometer
            ))
        }
        let timelines = [
            PressureTimeline(entries: barometer, source: .weather, unit: .hectopascals),
            PressureTimeline(entries: barometer, source: .barometer, unit: .hectopascals)
        ]
        let moments = PressureMoments(timelines: timelines, migraines: [])
        let expectedWidth: TimeInterval = 60

        let actual = try #require(moments.moment(at: midnight + 60))

        #expect(moments.width == expectedWidth)
        #expect(actual.readings.first?.pressure == nil)
        #expect(actual.readings.last?.pressure == Measurement(value: 1_001, unit: UnitPressure.hectopascals))
    }

    @Test func migrainesStretchTheMomentsAndEachShowsInTheMomentItStartedIn() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 2).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let late = midnight + 5 * 3_600 + 120
        let early = midnight - 2 * 3_600
        let atNextStart = midnight + 3_600
        let inFirst = midnight + 3_599
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: [late, atNextStart, inFirst, early]
        )
        let expectedSpan = DateInterval(start: midnight - 2 * 3_600, end: midnight + 6 * 3_600)

        let first = try #require(moments.moment(at: midnight))
        let second = try #require(moments.moment(at: midnight + 3_600))
        let last = try #require(moments.moment(at: late))

        #expect(moments.span == expectedSpan)
        #expect(first.migraines == [inFirst])
        #expect(second.migraines == [atNextStart])
        #expect(last.migraines == [late])
        #expect(last.readings.first?.pressure == nil)
    }

    @Test func aMomentsMigrainesRunOldestFirstWhateverTheOrderGiven() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [PressureHistoryEntry.reading(PressureReading(
            pressure: Measurement(value: 1_010, unit: .hectopascals),
            timestamp: midnight,
            source: .weather
        ))]
        let first = midnight + 300
        let second = midnight + 1_800
        let third = midnight + 3_000
        let moments = PressureMoments(
            timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)],
            migraines: [third, first, second]
        )
        let expected = [first, second, third]

        let actual = try #require(moments.moment(at: midnight))

        #expect(actual.migraines == expected)
    }

    @Test func aMomentHoldingASegmentsEndAtAGapIsAGapEdgeAndTheLinesOwnEndsAreNot() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0, 1, 3, 4].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)], migraines: [])
        let expected = [false, true, false, true, false]

        let actual = (0 ..< 5).map { moments.moment(at: midnight + Double($0) * 3_600)?.isGapEdge }

        #expect(actual == expected)
    }

    @Test func aLonePointBetweenTwoGapsIsAGapEdge() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [0, 2, 4].map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010, unit: .hectopascals),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(timelines: [PressureTimeline(entries: entries, source: .weather, unit: .hectopascals)], migraines: [])
        let expected = [true, false, true, false, true]

        let actual = (0 ..< 5).map { moments.moment(at: midnight + Double($0) * 3_600)?.isGapEdge }

        #expect(actual == expected)
    }

    @Test func aMomentCallsForAnImpactWithAMigraineOrAGapEdgeAndASelectionOtherwise() {
        let interval = DateInterval(start: Date(timeIntervalSince1970: 1_797_379_200), duration: 3_600)
        let plain = PressureMoment(interval: interval, readings: [], conditions: [], migraines: [], isGapEdge: false)
        let migraine = PressureMoment(interval: interval, readings: [], conditions: [], migraines: [interval.start], isGapEdge: false)
        let edge = PressureMoment(interval: interval, readings: [], conditions: [], migraines: [], isGapEdge: true)
        let both = PressureMoment(interval: interval, readings: [], conditions: [], migraines: [interval.start], isGapEdge: true)
        let expected: [PressureMoment.Feedback] = [.selection, .impact, .impact, .impact]

        let actual = [plain, migraine, edge, both].map(\.feedback)

        #expect(actual == expected)
    }

    @Test func pressuresAndChangesAreInTheTimelinesUnit() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [29.90, 29.95, 30.00, 30.02].enumerated().map { hour, pressure in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: pressure, unit: .inchesOfMercury),
                timestamp: midnight + Double(hour) * 3_600,
                source: .weather
            ))
        }
        let moments = PressureMoments(timelines: [PressureTimeline(entries: entries, source: .weather, unit: .inchesOfMercury)], migraines: [])

        let actual = try #require(moments.moment(at: midnight + 3 * 3_600)?.readings.first)
        let change = try #require(actual.threeHourChange)

        #expect(actual.pressure?.unit == UnitPressure.inchesOfMercury)
        #expect(change.unit == UnitPressure.inchesOfMercury)
        #expect(abs(change.value - 0.12) < 1e-9)
    }
}

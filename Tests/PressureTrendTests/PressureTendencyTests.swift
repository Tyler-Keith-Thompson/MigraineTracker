import BarometerService
import Foundation
import Testing
@testable import PressureTrend

// Pressures are in hectopascals with few enough fractional digits that their differences are exact
// doubles, except where a test says otherwise, so the changes are pinned exactly.
@Suite
struct PressureTendencyTests {
    @Test func aFallOf2Point4HectopascalsOverThreeHoursIsFallingFast() throws {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_015.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_013.8, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_012.6, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expectedChange = -2.4
        let expectedTrend = PressureTendency.Trend.fallingFast

        let sut = PressureTendency(readings: readings, at: now)

        // 1012.6 and 1015.0 aren't exact doubles, so their difference is within a rounding of -2.4.
        let actual = try #require(sut.threeHourChange)
        #expect(actual.unit == .hectopascals)
        #expect(abs(actual.value - expectedChange) < 1e-9)
        #expect(sut.trend == expectedTrend)
    }

    @Test func aFallOf1Point5HectopascalsIsFalling() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_010.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_008.5, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expectedChange = Measurement(value: -1.5, unit: UnitPressure.hectopascals)
        let expectedTrend = PressureTendency.Trend.falling

        let sut = PressureTendency(readings: readings, at: now)

        #expect(sut.threeHourChange == expectedChange)
        #expect(sut.trend == expectedTrend)
    }

    @Test func aRiseOf1Point5HectopascalsIsRising() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_010.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_011.5, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expectedChange = Measurement(value: 1.5, unit: UnitPressure.hectopascals)
        let expectedTrend = PressureTendency.Trend.rising

        let sut = PressureTendency(readings: readings, at: now)

        #expect(sut.threeHourChange == expectedChange)
        #expect(sut.trend == expectedTrend)
    }

    @Test func aChangeOfHalfAHectopascalIsSteady() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_010.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_010.5, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expectedChange = Measurement(value: 0.5, unit: UnitPressure.hectopascals)
        let expectedTrend = PressureTendency.Trend.steady

        let sut = PressureTendency(readings: readings, at: now)

        #expect(sut.threeHourChange == expectedChange)
        #expect(sut.trend == expectedTrend)
    }

    @Test func theTwentyFourHourChangeIsFromTheReadingADayBeforeTheNewest() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-24 * 3_600),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_018.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-12 * 3_600),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expectedThreeHourChange = Measurement(value: -4.0, unit: UnitPressure.hectopascals)
        let expectedTwentyFourHourChange = Measurement(value: -8.0, unit: UnitPressure.hectopascals)

        let sut = PressureTendency(readings: readings, at: now)

        #expect(sut.threeHourChange == expectedThreeHourChange)
        #expect(sut.twentyFourHourChange == expectedTwentyFourHourChange)
    }

    @Test func theTwentyFourHourChangeIsUnknownWithNoReadingFromADayBefore() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-23 * 3_600),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expectedThreeHourChange = Measurement(value: -4.0, unit: UnitPressure.hectopascals)

        let sut = PressureTendency(readings: readings, at: now)

        #expect(sut.threeHourChange == expectedThreeHourChange)
        #expect(sut.twentyFourHourChange == nil)
    }

    @Test(arguments: [
        (-2.0, PressureTendency.Trend.fallingFast),
        (-1.937_5, .falling),
        (-1.0, .falling),
        (-0.937_5, .steady),
        (0.0, .steady),
        (0.937_5, .steady),
        (1.0, .rising)
    ])
    func theTrendChangesAtOneAndTwoHectopascals(change: Double, expected: PressureTendency.Trend) {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_000.0 + change, unit: .hectopascals), timestamp: now, source: .weather)
        ]

        let actual = PressureTendency(readings: readings, at: now).trend

        #expect(actual == expected)
    }

    @Test func noReadingsTellNothing() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings: [PressureReading] = []
        let expectedTrend = PressureTendency.Trend.unknown

        let sut = PressureTendency(readings: readings, at: now)

        #expect(sut.threeHourChange == nil)
        #expect(sut.twentyFourHourChange == nil)
        #expect(sut.trend == expectedTrend)
    }

    @Test func oneReadingTellsNothing() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(pressure: Measurement(value: 1_010.0, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expectedTrend = PressureTendency.Trend.unknown

        let sut = PressureTendency(readings: readings, at: now)

        #expect(sut.threeHourChange == nil)
        #expect(sut.twentyFourHourChange == nil)
        #expect(sut.trend == expectedTrend)
    }

    @Test func aNewestReadingMoreThanHalfAnHourOldTellsNothing() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let newest = now.addingTimeInterval(-30 * 60 - 1)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                timestamp: newest.addingTimeInterval(-24 * 3_600),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                timestamp: newest.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: newest, source: .weather)
        ]
        let expectedTrend = PressureTendency.Trend.unknown

        let sut = PressureTendency(readings: readings, at: now)

        #expect(sut.threeHourChange == nil)
        #expect(sut.twentyFourHourChange == nil)
        #expect(sut.trend == expectedTrend)
    }

    @Test func aNewestReadingExactlyHalfAnHourOldCounts() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let newest = now.addingTimeInterval(-30 * 60)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                timestamp: newest.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: newest, source: .weather)
        ]
        let expected = Measurement(value: -4.0, unit: UnitPressure.hectopascals)

        let actual = PressureTendency(readings: readings, at: now).threeHourChange

        #expect(actual == expected)
    }

    @Test func aReadingAfterTheMomentAskedAboutCountsAsCurrent() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let newest = now.addingTimeInterval(10 * 60)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                timestamp: newest.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: newest, source: .weather)
        ]
        let expected = Measurement(value: -4.0, unit: UnitPressure.hectopascals)

        let actual = PressureTendency(readings: readings, at: now).threeHourChange

        #expect(actual == expected)
    }

    @Test func noReadingWithinHalfAnHourOfThreeHoursBeforeTellsNothing() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600 - 30 * 60 - 1),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_014.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600 + 30 * 60 + 1),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expectedTrend = PressureTendency.Trend.unknown

        let sut = PressureTendency(readings: readings, at: now)

        #expect(sut.threeHourChange == nil)
        #expect(sut.trend == expectedTrend)
    }

    @Test(arguments: [-30.0 * 60, 30.0 * 60])
    func aReadingExactlyHalfAnHourFromThreeHoursBeforeCounts(offset: TimeInterval) {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600 + offset),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expected = Measurement(value: -4.0, unit: UnitPressure.hectopascals)

        let actual = PressureTendency(readings: readings, at: now).threeHourChange

        #expect(actual == expected)
    }

    @Test(arguments: [-30.0 * 60, 30.0 * 60])
    func aReadingExactlyHalfAnHourFromADayBeforeCounts(offset: TimeInterval) {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-24 * 3_600 + offset),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expected = Measurement(value: -8.0, unit: UnitPressure.hectopascals)

        let actual = PressureTendency(readings: readings, at: now).twentyFourHourChange

        #expect(actual == expected)
    }

    @Test func theReadingClosestToThreeHoursBeforeCounts() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600 - 10 * 60),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_001.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600 + 5 * 60),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_005.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600 + 20 * 60),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_002.0, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expected = Measurement(value: 1.0, unit: UnitPressure.hectopascals)

        let actual = PressureTendency(readings: readings, at: now).threeHourChange

        #expect(actual == expected)
    }

    @Test func betweenTwoReadingsEquallyCloseToThreeHoursBeforeTheEarlierCounts() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 1_004.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600 + 15 * 60),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_000.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600 - 15 * 60),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_002.0, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expected = Measurement(value: 2.0, unit: UnitPressure.hectopascals)

        let actual = PressureTendency(readings: readings, at: now).threeHourChange

        #expect(actual == expected)
    }

    @Test func readingsInAnyOrderGiveTheSameTendency() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let oldestFirst = [
            PressureReading(
                pressure: Measurement(value: 1_020.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-24 * 3_600),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_016.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(
                pressure: Measurement(value: 1_014.0, unit: .hectopascals),
                timestamp: now.addingTimeInterval(-3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 1_012.0, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let shuffled = [oldestFirst[2], oldestFirst[3], oldestFirst[0], oldestFirst[1]]
        let expected = PressureTendency(readings: oldestFirst, at: now)
        let expectedThreeHourChange = Measurement(value: -4.0, unit: UnitPressure.hectopascals)

        let actual = PressureTendency(readings: shuffled, at: now)

        #expect(actual == expected)
        #expect(actual.threeHourChange == expectedThreeHourChange)
    }

    @Test func readingsTakenAtTheSameMomentCountAsTheirMedian() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let threeHoursBefore = now.addingTimeInterval(-3 * 3_600)
        let readings = [
            PressureReading(pressure: Measurement(value: 1_006.0, unit: .hectopascals), timestamp: threeHoursBefore, source: .weather),
            PressureReading(pressure: Measurement(value: 1_000.0, unit: .hectopascals), timestamp: threeHoursBefore, source: .weather),
            PressureReading(pressure: Measurement(value: 1_001.0, unit: .hectopascals), timestamp: threeHoursBefore, source: .weather),
            PressureReading(pressure: Measurement(value: 1_003.0, unit: .hectopascals), timestamp: now, source: .weather),
            PressureReading(pressure: Measurement(value: 1_001.0, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        // The newest moment's median is 1002, the middle of two; the earlier one's is 1001.
        let expected = Measurement(value: 1.0, unit: UnitPressure.hectopascals)

        let actual = PressureTendency(readings: readings, at: now).threeHourChange

        #expect(actual == expected)
    }

    @Test func readingsInOtherUnitsAreComparedInHectopascals() {
        let now = Date(timeIntervalSince1970: 1_797_349_200)
        let readings = [
            PressureReading(
                pressure: Measurement(value: 100.0, unit: .kilopascals),
                timestamp: now.addingTimeInterval(-3 * 3_600),
                source: .weather
            ),
            PressureReading(pressure: Measurement(value: 998.0, unit: .hectopascals), timestamp: now, source: .weather)
        ]
        let expectedChange = Measurement(value: -2.0, unit: UnitPressure.hectopascals)
        let expectedTrend = PressureTendency.Trend.fallingFast

        let sut = PressureTendency(readings: readings, at: now)

        #expect(sut.threeHourChange == expectedChange)
        #expect(sut.trend == expectedTrend)
    }
}

import BarometerService
import Foundation
import PressureUnits
import Testing
@testable import PressureHistogramModule

// Timestamps count from 2026-12-16 00:00 UTC, a whole hour and minute since the reference date, so
// the stretches readings fall in are easy to see. Bucket bounds are compared as measurements built
// from the same decimal literals a person reads, which the histogram's bounds equal exactly.
@Suite
struct PressureHistogramTests {
    @Test func hourlyWeatherReadingsAreCountedInOneHectopascalBucketsByTheirRoundedPressure() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let pressures = [1_012.4, 1_012.6, 1_014.0, 1_013.49, 1_012.5]
        let readings = pressures.enumerated().map { hour, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            )
        }
        let expected = [
            PressureHistogram.Bucket(
                lowerBound: Measurement(value: 1_012, unit: .hectopascals),
                upperBound: Measurement(value: 1_013, unit: .hectopascals),
                count: 1
            ),
            PressureHistogram.Bucket(
                lowerBound: Measurement(value: 1_013, unit: .hectopascals),
                upperBound: Measurement(value: 1_014, unit: .hectopascals),
                count: 3
            ),
            PressureHistogram.Bucket(
                lowerBound: Measurement(value: 1_014, unit: .hectopascals),
                upperBound: Measurement(value: 1_015, unit: .hectopascals),
                count: 1
            )
        ]

        let sut = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals)

        #expect(sut.buckets == expected)
    }

    @Test func emptyBucketsBetweenTheLowestAndTheHighestPressureAreIncludedWithACountOfZero() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let readings = [
            PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: midnight, source: .weather),
            PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: midnight.addingTimeInterval(3_600), source: .weather)
        ]
        let expectedCounts = [1, 0, 0, 1]
        let expectedLowerBounds = [1_010.0, 1_011, 1_012, 1_013].map { Measurement(value: $0, unit: UnitPressure.hectopascals) }

        let sut = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals)

        #expect(sut.buckets.map(\.count) == expectedCounts)
        #expect(sut.buckets.map(\.lowerBound) == expectedLowerBounds)
    }

    // 29.91 / 0.03 in doubles is 996.9999999999999, so a pressure on a bucket's lower bound would land
    // in the bucket below if the binning divided doubles.
    @Test func inInchesOfMercuryBucketsAre3HundredthsWideAndAPressureOnABoundStartsItsBucket() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let pressures = [29.91, 29.93, 29.94, 29.90]
        let readings = pressures.enumerated().map { hour, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .inchesOfMercury),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            )
        }
        let expected = [
            PressureHistogram.Bucket(
                lowerBound: Measurement(value: 29.88, unit: .inchesOfMercury),
                upperBound: Measurement(value: 29.91, unit: .inchesOfMercury),
                count: 1
            ),
            PressureHistogram.Bucket(
                lowerBound: Measurement(value: 29.91, unit: .inchesOfMercury),
                upperBound: Measurement(value: 29.94, unit: .inchesOfMercury),
                count: 2
            ),
            PressureHistogram.Bucket(
                lowerBound: Measurement(value: 29.94, unit: .inchesOfMercury),
                upperBound: Measurement(value: 29.97, unit: .inchesOfMercury),
                count: 1
            )
        ]

        let sut = PressureHistogram(readings: readings, source: .weather, unit: .inchesOfMercury)

        #expect(sut.buckets == expected)
    }

    @Test func aPressureInHectopascalsIsBinnedByWhatItReadsInInchesOfMercury() {
        let reading = PressureReading(
            pressure: Measurement(value: 1_013.25, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_379_200),
            source: .weather
        )
        let expectedBucket = PressureHistogram.Bucket(
            lowerBound: Measurement(value: 29.91, unit: .inchesOfMercury),
            upperBound: Measurement(value: 29.94, unit: .inchesOfMercury),
            count: 1
        )
        let expectedRange = Measurement(value: 29.92, unit: UnitPressure.inchesOfMercury) ... Measurement(value: 29.92, unit: .inchesOfMercury)

        let sut = PressureHistogram(readings: [reading], source: .weather, unit: .inchesOfMercury)

        #expect(sut.buckets == [expectedBucket])
        #expect(sut.pressureRange == expectedRange)
        #expect(sut.unit == .inchesOfMercury)
    }

    @Test func onlyTheEarliestWeatherReadingInEachHourCounts() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let readings = [
            PressureReading(pressure: Measurement(value: 1_020, unit: .hectopascals), timestamp: midnight + 1_800, source: .weather),
            PressureReading(pressure: Measurement(value: 1_010, unit: .hectopascals), timestamp: midnight, source: .weather),
            PressureReading(pressure: Measurement(value: 1_011, unit: .hectopascals), timestamp: midnight + 3_599, source: .weather),
            PressureReading(pressure: Measurement(value: 1_012, unit: .hectopascals), timestamp: midnight + 3_600, source: .weather)
        ]
        let expectedCounts = [1, 0, 1]
        let expectedRange = Measurement(value: 1_010, unit: UnitPressure.hectopascals) ... Measurement(value: 1_012, unit: .hectopascals)

        let sut = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals)

        #expect(sut.buckets.map(\.count) == expectedCounts)
        #expect(sut.pressureRange == expectedRange)
    }

    @Test func barometerReadingsCountOncePerMinute() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let readings = stride(from: 0.0, to: 120, by: 10).map { second in
            PressureReading(pressure: Measurement(value: 1_000, unit: .hectopascals), timestamp: midnight + second, source: .barometer)
        }
        let expected = [
            PressureHistogram.Bucket(
                lowerBound: Measurement(value: 1_000, unit: .hectopascals),
                upperBound: Measurement(value: 1_001, unit: .hectopascals),
                count: 2
            )
        ]

        let sut = PressureHistogram(readings: readings, source: .barometer, unit: .hectopascals)

        #expect(sut.buckets == expected)
        #expect(sut.source == .barometer)
    }

    @Test func ofReadingsTakenAtTheSameMomentTheLowerPressureCounts() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let readings = [
            PressureReading(pressure: Measurement(value: 1_005, unit: .hectopascals), timestamp: midnight, source: .weather),
            PressureReading(pressure: Measurement(value: 1_003, unit: .hectopascals), timestamp: midnight, source: .weather),
            PressureReading(pressure: Measurement(value: 1_004, unit: .hectopascals), timestamp: midnight, source: .weather)
        ]
        let expectedLowerBounds = [Measurement(value: 1_003, unit: UnitPressure.hectopascals)]

        let sut = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals)

        #expect(sut.buckets.map(\.lowerBound) == expectedLowerBounds)
    }

    @Test func readingsFromTheOtherSourceDoNotCount() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let readings = [
            PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: midnight, source: .weather),
            PressureReading(pressure: Measurement(value: 990, unit: .hectopascals), timestamp: midnight.addingTimeInterval(3_600), source: .barometer)
        ]
        let expectedWeather = [Measurement(value: 1_013, unit: UnitPressure.hectopascals)]
        let expectedBarometer = [Measurement(value: 990, unit: UnitPressure.hectopascals)]

        let weather = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals)
        let barometer = PressureHistogram(readings: readings, source: .barometer, unit: .hectopascals)

        #expect(weather.buckets.map(\.lowerBound) == expectedWeather)
        #expect(barometer.buckets.map(\.lowerBound) == expectedBarometer)
    }

    @Test func noReadingsMakeNoBucketsAndNoRange() {
        let sut = PressureHistogram(readings: [], source: .weather, unit: .inchesOfMercury)

        #expect(sut.buckets.isEmpty)
        #expect(sut.pressureRange == nil)
        #expect(sut.mostCommon == nil)
    }

    @Test func oneReadingMakesOneBucketOfOne() {
        let reading = PressureReading(
            pressure: Measurement(value: 999.7, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_379_200),
            source: .barometer
        )
        let expected = [
            PressureHistogram.Bucket(
                lowerBound: Measurement(value: 1_000, unit: .hectopascals),
                upperBound: Measurement(value: 1_001, unit: .hectopascals),
                count: 1
            )
        ]

        let sut = PressureHistogram(readings: [reading], source: .barometer, unit: .hectopascals)

        #expect(sut.buckets == expected)
        #expect(sut.mostCommon == expected.first)
    }

    @Test(arguments: [Double.nan, .infinity, -.infinity, 0, -5, 2_000, 2_500])
    func aDamagedPressureDoesNotCountAndTheNextReadingInItsHourDoes(_ damaged: Double) {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let readings = [
            PressureReading(pressure: Measurement(value: damaged, unit: .hectopascals), timestamp: midnight, source: .weather),
            PressureReading(pressure: Measurement(value: 1_008, unit: .hectopascals), timestamp: midnight.addingTimeInterval(60), source: .weather)
        ]
        let expectedLowerBounds = [Measurement(value: 1_008, unit: UnitPressure.hectopascals)]

        let sut = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals)

        #expect(sut.buckets.map(\.lowerBound) == expectedLowerBounds)
    }

    @Test(arguments: [0.001, 1_999.4])
    func aPressureJustInsideTheCountedRangeCounts(_ pressure: Double) {
        let reading = PressureReading(
            pressure: Measurement(value: pressure, unit: .hectopascals),
            timestamp: Date(timeIntervalSince1970: 1_797_379_200),
            source: .weather
        )
        let expectedCount = 1

        let sut = PressureHistogram(readings: [reading], source: .weather, unit: .hectopascals)

        #expect(sut.buckets.map(\.count).reduce(0, +) == expectedCount)
    }

    @Test func theMostCommonBucketIsTheLowestOfThoseTied() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let pressures = [1_015.0, 1_012, 1_015, 1_012, 1_013]
        let readings = pressures.enumerated().map { hour, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            )
        }
        let expected = PressureHistogram.Bucket(
            lowerBound: Measurement(value: 1_012, unit: .hectopascals),
            upperBound: Measurement(value: 1_013, unit: .hectopascals),
            count: 2
        )

        let sut = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals)

        #expect(sut.mostCommon == expected)
    }

    @Test func theMostCommonBucketIsTheOneWithTheHighestCount() {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let pressures = [1_012.0, 1_014, 1_014, 1_013]
        let readings = pressures.enumerated().map { hour, pressure in
            PressureReading(
                pressure: Measurement(value: pressure, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            )
        }
        let expectedLowerBound = Measurement(value: 1_014, unit: UnitPressure.hectopascals)
        let expectedCount = 2

        let sut = PressureHistogram(readings: readings, source: .weather, unit: .hectopascals)

        #expect(sut.mostCommon?.lowerBound == expectedLowerBound)
        #expect(sut.mostCommon?.count == expectedCount)
    }
}

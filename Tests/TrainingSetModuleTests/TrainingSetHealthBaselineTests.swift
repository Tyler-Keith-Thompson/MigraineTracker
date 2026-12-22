import BarometerService
import Foundation
import HealthService
import PressureHistory
import Testing
import TrainingSetModule

// Hand-worked baselines, each at one hour, 2026-12-16 12:00 UTC, which has a weather reading. Day k is
// the 24 hours that end k days before the hour, for k from 1 to 30, so nothing in the day up to the
// hour or after it counts. See TrainingSetHealthBaselinePropertyTests.swift for the naive reference.
@Suite
struct TrainingSetHealthBaselineTests {
    // Nine days, each one measurement an hour before the day ends; day 1 holds an earlier one too,
    // which its latest passes over. One in the day up to the hour and one after it, both far off,
    // count for nothing: the median of the nine is 50.
    @Test func aMeasurementsBaselineIsTheMedianOfEachEarlierDaysLatestAndNothingFromTheLastDay() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let day: TimeInterval = 86_400
        func measurement(at offset: TimeInterval, _ value: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(offset), end: hour.addingTimeInterval(offset), value: value)
        }
        let daily: [Double] = [50, 60, 40, 55, 45, 70, 30, 65, 35]
        let samples = daily.enumerated().map { index, value in measurement(at: -Double(index + 1) * day - 3_600, value) }
            + [measurement(at: -day - 5 * 3_600, 999), measurement(at: -3_600, 1_000), measurement(at: 3_600, 1_000)]
        let health = HealthSamples([.heartRateVariability: samples, .restingHeartRate: samples, .wristTemperature: samples])
        let expected = TrainingExample.HealthBaselines(heartRateVariability: 50, restingHeartRate: 50, wristTemperature: 50)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.baselines
        #expect(actual == expected)
    }

    // Day 1 ends exactly a day before the hour and day 30 exactly 30 days before; a measurement
    // ending exactly 31 days before is day 31's, out. Six days give no baseline, seven do: 61 to 66
    // and 99, whose median is 64.
    @Test func aBaselineNeedsSevenOfTheThirtyDays() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let day: TimeInterval = 86_400
        func measurement(daysBefore days: Double, _ value: Double) -> HealthSample {
            let end = hour.addingTimeInterval(-days * day)
            return HealthSample(start: end.addingTimeInterval(-60), end: end, value: value)
        }
        let six = [1.0, 2, 3, 4, 5, 6].map { measurement(daysBefore: $0, 60 + $0) }
        let healths = [
            six,
            six + [measurement(daysBefore: 31, 99)],
            six + [measurement(daysBefore: 30, 99)]
        ].map { HealthSamples([.restingHeartRate: $0]) }
        let expected: [Double?] = [nil, nil, 64]

        let actual = try healths.map { health in
            let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)
            return try #require(sut.examples.first).features.health.baselines.restingHeartRate
        }

        #expect(actual == expected)
    }

    // Eight days of 1 through 8: the mean of the middle two.
    @Test func anEvenNumberOfDaysGivesTheMeanOfTheMiddleTwo() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let samples = (1 ... 8).map { days in
            let end = hour.addingTimeInterval(-Double(days) * 86_400 - 60)
            return HealthSample(start: end, end: end, value: Double(days))
        }
        let expected = 4.5

        let sut = try TrainingSet(
            entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: HealthSamples([.wristTemperature: samples])
        )

        let actual = try #require(sut.examples.first).features.health.baselines.wristTemperature
        #expect(actual == expected)
    }

    // Two hours of steps on each of days 1 to 8 but day 4, which holds none: the phone may have been
    // off, so it doesn't count. The seven days' sums are 3,000, 5,000, 7,000, 11,000, 13,000, 15,000
    // and 17,000: the median 11,000.
    @Test func theStepsBaselineIsTheMedianOfTheDaysWithSteps() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let samples = [1, 2, 3, 5, 6, 7, 8].flatMap { days in
            let dayEnd = hour.addingTimeInterval(-Double(days) * 86_400)
            return [
                HealthSample(start: dayEnd.addingTimeInterval(-7_200), end: dayEnd.addingTimeInterval(-3_600), value: Double(days) * 1_000),
                HealthSample(start: dayEnd.addingTimeInterval(-3_600), end: dayEnd, value: Double(days) * 1_000 + 1_000)
            ]
        }
        let expected: Double = 11_000

        let sut = try TrainingSet(
            entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: HealthSamples([.steps: samples])
        )

        let actual = try #require(sut.examples.first).features.health.baselines.steps
        #expect(actual == expected)
    }

    // Water on days 1 to 9 but day 5, which holds none: a day without a log is one the person didn't
    // log, so it doesn't count, unlike the caffeine's. The eight days' sums are 1,000 through 1,800 by
    // a hundred, 1,400 left out: the median of 1,300 and 1,500 is 1,400. Water in the day up to the
    // hour counts for nothing.
    @Test func theWatersBaselineIsTheMedianOfTheDaysWithWaterLogged() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let samples = [1, 2, 3, 4, 6, 7, 8, 9].map { days in
            let end = hour.addingTimeInterval(-Double(days) * 86_400 - 600)
            return HealthSample(start: end, end: end, value: 900 + Double(days) * 100)
        } + [HealthSample(start: hour.addingTimeInterval(-600), end: hour.addingTimeInterval(-600), value: 9_000)]
        let expected: Double = 1_400

        let sut = try TrainingSet(
            entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: HealthSamples([.water: samples])
        )

        let actual = try #require(sut.examples.first).features.health.baselines.water
        #expect(actual == expected)
    }

    // 100 mg on days 1 to 4 and day 8: days 1 to 8 count, the three without a log as 0, so the median
    // is 100. Counting the 22 days before the earliest log as 0 too would make it 0. Logs on days 1
    // to 5 alone are five days, too few.
    @Test func aLoggedAmountCountsTheDaysWithoutALogAsNoneFromTheEarliestLog() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func logs(onDays days: [Int]) -> [HealthSample] {
            days.map { days in
                let end = hour.addingTimeInterval(-Double(days) * 86_400 - 7_200)
                return HealthSample(start: end.addingTimeInterval(-3_600), end: end, value: 100)
            }
        }
        let healths = [
            HealthSamples([.caffeine: logs(onDays: [1, 2, 3, 4, 8])]),
            HealthSamples([.caffeine: logs(onDays: [1, 2, 3, 4, 5])])
        ]
        let expected: [Double?] = [100, nil]

        let actual = try healths.map { health in
            let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)
            return try #require(sut.examples.first).features.health.baselines.caffeine
        }

        #expect(actual == expected)
    }

    // One drink logged nine days before: nine days count, eight of them none, so the usual is none,
    // which still says the person logs their drinks.
    @Test func oneDrinkLoggedLongEnoughAgoGivesAUsualOfNone() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let end = hour.addingTimeInterval(-9 * 86_400 - 3_600)
        let health = HealthSamples([.alcoholicBeverages: [HealthSample(start: end.addingTimeInterval(-60), end: end, value: 1)]])
        let expected: Double = 0

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.baselines.alcoholicBeverages
        #expect(actual == expected)
    }

    @Test func noHealthDataGivesNoBaselines() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let expected = TrainingExample.HealthFeatures()

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: HealthSamples())

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
    }
}

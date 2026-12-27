import BarometerService
import Foundation
import HealthService
import PressureHistory
import Testing
import TrainingSetModule

// Hand-worked sleep detail at one hour, 2026-12-16 12:00 UTC, after a night from 23:00 to 07:00
// (13 to 5 hours before it). See TrainingSetHealthPropertyTests.swift for the naive reference.
@Suite
struct TrainingSetSleepDetailTests {
    // The night: asleep from 13 to 9 hours before and from 8.5 to 5. Deep sleep for an hour in it;
    // REM for an hour in it and from 5.5 to 4 hours before, clipped to its end; awake for the half
    // hour between. In bed from 13.5 to 4.5 hours before, joined to the night; an in-bed record the
    // day before doesn't touch it.
    @Test func theStagesAreClippedToTheMainSleepAndTheTimeInBedJoinsItsRecords() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func record(_ from: Double, _ to: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(from * 3_600), end: hour.addingTimeInterval(to * 3_600), value: 1)
        }
        let health = HealthSamples([
            .sleep: [record(-13, -9), record(-8.5, -5)],
            .deepSleep: [record(-12, -11)],
            .remSleep: [record(-7, -6), record(-5.5, -4)],
            .sleepAwake: [record(-9, -8.5)],
            .sleepInBed: [record(-13.5, -4.5), record(-30, -29)]
        ])
        let expected = TrainingExample.HealthSleepFeatures(
            timeInBedHours: 9,
            deepSleepHours: 1,
            remSleepHours: 1.5,
            awakeHours: 0.5
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.sleep
        #expect(actual == expected)
    }

    // A source that records no stage gives none; one that records only time awake gives no deep or
    // REM sleep rather than unknown.
    @Test(arguments: [false, true])
    func withoutAStageInTheNightTheStagesAreMissingAndWithOneTheOthersAreZero(awake: Bool) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func record(_ from: Double, _ to: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(from * 3_600), end: hour.addingTimeInterval(to * 3_600), value: 1)
        }
        let health = HealthSamples([
            .sleep: [record(-13, -5)],
            .deepSleep: [record(-40, -39)],
            .sleepAwake: awake ? [record(-10, -9.75)] : []
        ])
        let expected = TrainingExample.HealthSleepFeatures(
            timeInBedHours: 8,
            deepSleepHours: awake ? 0 : nil,
            remSleepHours: awake ? 0 : nil,
            awakeHours: awake ? 0.25 : nil
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.sleep
        #expect(actual == expected)
    }

    // Seven nights before from 23:00 to 07:00 make the usual; tonight began at 00:30 and ended at
    // 07:00. The breathing disturbances of those nights, 2 to 8, make a usual of 5, against tonight's 9.
    // With six nights there is no usual.
    @Test(arguments: [7, 6])
    func bedtimeWakeTimeAndBreathingAreAgainstTheMedianOfTheNightsBefore(nights: Int) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func record(_ from: Double, _ to: Double, _ value: Double = 1) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(from * 3_600), end: hour.addingTimeInterval(to * 3_600), value: value)
        }
        let before = (1 ... nights).map { Double(-24 * $0) }
        let health = HealthSamples([
            .sleep: before.map { record($0 - 13, $0 - 5) } + [record(-11.5, -5)],
            .sleepingBreathingDisturbances: before.enumerated().map { record($1 - 5.5, $1 - 5, Double($0 + 2)) } + [record(-5.5, -5, 9)]
        ])
        let usual = nights >= 7
        let expected = TrainingExample.HealthSleepFeatures(
            timeInBedHours: 6.5,
            bedtimeFromUsual: usual ? 1.5 : nil,
            wakeTimeFromUsual: usual ? 0 : nil,
            breathingDisturbances: TrainingExample.HealthValueFeatures(value: 9, fromUsual: usual ? 4 : nil)
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.sleep
        #expect(actual == expected)
    }

    // Breathing disturbances and stages, but no sleep, as when the person shares some kinds alone. The
    // breathing at 07:00 answers from noon on, 9 against a usual of 5 from the seven days before.
    @Test func withoutSleepOnlyTheBreathingAnswersAndOnlyFromNoon() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 24).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        func record(_ from: Double, _ to: Double, _ value: Double = 1) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(from * 3_600), end: midnight.addingTimeInterval(to * 3_600), value: value)
        }
        let before = (1 ... 7).map { Double(-24 * $0) }
        let health = HealthSamples([
            .deepSleep: ([0] + before).map { record($0 + 1, $0 + 3) },
            .sleepInBed: ([0] + before).map { record($0 - 1, $0 + 7) },
            .sleepingBreathingDisturbances: before.enumerated().map { record($1 + 6.5, $1 + 7, Double($0 + 2)) } + [record(6.5, 7, 9)]
        ])
        let morning = TrainingExample.HealthSleepFeatures()
        let afternoon = TrainingExample.HealthSleepFeatures(
            breathingDisturbances: TrainingExample.HealthValueFeatures(value: 9, fromUsual: 4)
        )
        let expected = Array(repeating: morning, count: 12) + Array(repeating: afternoon, count: 12)

        let sut = try TrainingSet(
            entries: entries,
            migraineStarts: [],
            hours: midnight ..< midnight.addingTimeInterval(24 * 3_600),
            health: health
        )

        let actual = sut.examples.map(\.features.health.sleep)
        #expect(actual == expected)
    }

    // Seven nights before from 23:00 to 07:00 with 1, 1.5, 2, 2, 2, 2.5 and 3 hours of deep sleep
    // make a usual of 2, against tonight's 1. An eighth night with no stage recorded counts for
    // nothing: with six staged nights there is no usual, and tonight's deep sleep is still read.
    @Test(arguments: [7, 6])
    func deepSleepIsAgainstTheMedianOfTheNightsBeforeThatRecordedStages(staged: Int) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func record(_ from: Double, _ to: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(from * 3_600), end: hour.addingTimeInterval(to * 3_600), value: 1)
        }
        let deep = [1, 1.5, 2, 2, 2, 2.5, 3].prefix(staged)
        let before = (1 ... 8).map { Double(-24 * $0) }
        let health = HealthSamples([
            .sleep: before.map { record($0 - 13, $0 - 5) } + [record(-13, -5)],
            .deepSleep: zip(before, deep).map { record($0 - 12, $0 - 12 + $1) } + [record(-12, -11)]
        ])
        let expected: Double? = staged >= 7 ? -1 : nil

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.sleep
        #expect(actual.deepSleepHours == 1)
        #expect(actual.deepSleepFromUsual == expected)
    }

    // The usual is read on the person's clock: in Chicago, summer time began on 14 March 2027, and
    // every night from 23:00 to 06:00 local is on time, though in UTC the two nights after the change
    // began an hour earlier than the seven before it, which would set a usual an hour later.
    @Test func theUsualIsReadOnTheClockOfTheCalendarsTimeZone() throws {
        // 2027-03-20 17:00 UTC, noon in Chicago.
        let hour = Date(timeIntervalSince1970: 1_805_562_000)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Chicago"))
        func record(_ from: Double, _ to: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(from * 3_600), end: hour.addingTimeInterval(to * 3_600), value: 1)
        }
        let summer = [0, 1, 2].map { day in record(Double(-24 * day) - 13, Double(-24 * day) - 6) }
        let changeNight = record(-24 * 6 - 12, -24 * 6 - 6)
        let winter = (7 ... 12).map { day in record(Double(-24 * day) - 12, Double(-24 * day) - 5) }
        let health = HealthSamples([.sleep: summer + [changeNight] + winter])
        let expected = TrainingExample.HealthSleepFeatures(timeInBedHours: 7, bedtimeFromUsual: 0, wakeTimeFromUsual: 0)

        let sut = try TrainingSet(
            entries: entries,
            migraineStarts: [],
            hours: hour ..< hour.addingTimeInterval(1),
            calendar: calendar,
            health: health
        )

        let actual = try #require(sut.examples.first).features.health.sleep
        #expect(actual == expected)
    }

    // Each night is the one read at noon, so the hour doesn't choose which count: at 23:00, nights
    // from 20:30 to 04:30, which ended more than the 18 hours of the main sleep before, still make
    // the usual and are tonight's, though the main sleep at 23:00 reads none. One night from 23:00 to
    // 07:00 among eight doesn't move the median.
    @Test func theUsualAndTheNightAreTheMainSleepsReadAtNoonWhateverTheHour() throws {
        // 2026-12-16 23:00 UTC.
        let hour = Date(timeIntervalSince1970: 1_797_462_000)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func record(_ from: Double, _ to: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(from * 3_600), end: hour.addingTimeInterval(to * 3_600), value: 1)
        }
        let nights: [HealthSample] = (0 ... 8).map { (day: Int) -> HealthSample in
            let shift = Double(-24 * day)
            return day == 3 ? record(shift - 24, shift - 16) : record(shift - 26.5, shift - 18.5)
        }
        let expected = TrainingExample.HealthSleepFeatures(bedtimeFromUsual: 0, wakeTimeFromUsual: 0)

        let sut = try TrainingSet(
            entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: HealthSamples([.sleep: nights])
        )

        let actual = try #require(sut.examples.first).features.health.sleep
        #expect(actual == expected)
    }

    // A person who sleeps from 23:00 to 07:00 slept in to 09:30 on the last of ten days. At 08:00
    // no day's night is compared, the late one's still under way as the early ones' are over, so the
    // late morning and the early ones answer alike: not at all. At 14:00 each is, against a usual
    // wake time of 07:00.
    @Test func beforeNoonNoNightIsComparedSoALateMorningAndAnEarlyOneAnswerAlike() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        func at(_ hours: Double) -> Date { midnight.addingTimeInterval(hours * 3_600) }
        let checked: [Double] = [-40, -34, -16, -10, 8, 14]
        let entries: [PressureHistoryEntry] = checked.map { (time: Double) -> PressureHistoryEntry in
            .reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: at(time), source: .weather))
        }
        let nights: [HealthSample] = (-9 ... 0).map { (day: Int) -> HealthSample in
            let midnightOfDay = Double(24 * day)
            let wake: Double = day == 0 ? 9.5 : 7
            return HealthSample(start: at(midnightOfDay - 1), end: at(midnightOfDay + wake), value: 1)
        }
        let expected: [Double?] = [nil, 0, nil, 0, nil, 2.5]

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: at(-48) ..< at(15), health: HealthSamples([.sleep: nights]))

        let actual: [Double?] = checked.map { (time: Double) -> Double? in
            sut.examples.first { $0.hour == at(time) }?.features.health.sleep.wakeTimeFromUsual
        }
        #expect(actual == expected)
    }

    // The deep sleep's usual is given beside its difference, both from noon on: before noon neither.
    @Test(arguments: [(hour: 12.0, expected: 2.0 as Double?), (hour: 11.0, expected: nil)])
    func theUsualDeepSleepIsGivenFromNoon(hour offset: Double, expected: Double?) throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let hour = midnight.addingTimeInterval(offset * 3_600)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func record(_ from: Double, _ to: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(from * 3_600), end: midnight.addingTimeInterval(to * 3_600), value: 1)
        }
        let days: [Double] = [0, -24, -48, -72, -96, -120, -144, -168]
        let health = HealthSamples([
            .sleep: days.map { record($0 - 1, $0 + 7) },
            .deepSleep: days.map { record($0 + 1, $0 + 3) }
        ])

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.sleep
        #expect(actual.usualDeepSleepHours == expected)
        let expectedFromUsual: Double? = expected == nil ? nil : 0
        #expect(actual.deepSleepFromUsual == expectedFromUsual)
        #expect(actual.deepSleepHours == 2)
    }
}

import BarometerService
import Foundation
import HealthService
import PressureHistory
import Testing
import TrainingSetModule

// Hand-worked hours asleep: the longest session of sleep (records less than 2 hours apart) that was
// over within the 18 hours up to the hour. Each test is at one hour of 2026-12-16 or 17 UTC, with a
// weather reading at it. See TrainingSetHealthPropertyTests.swift for the naive reference.
@Suite
struct TrainingSetSleepTests {
    // A night recorded as one sample, 23:00 to 07:00. At 05:00 the night is still under way, so the
    // hour reads none, not the night before, which ended 22 hours before. On a day a migraine woke
    // the person at 05:00, the night ended then: 6 hours.
    @Test func aNightRecordedAsOneSampleStillUnderWayAtTheHourReadsNoneAndOneEndedByItReadsItsLength() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_465_600)
        let hour = midnight.addingTimeInterval(5 * 3_600)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func asleep(fromHoursAfterMidnight start: Double, to end: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(start * 3_600), end: midnight.addingTimeInterval(end * 3_600), value: 1)
        }
        let stillAsleep = HealthSamples([.sleep: [asleep(fromHoursAfterMidnight: -25, to: -17), asleep(fromHoursAfterMidnight: -1, to: 7)]])
        let wokenEarly = HealthSamples([.sleep: [asleep(fromHoursAfterMidnight: -25, to: -17), asleep(fromHoursAfterMidnight: -1, to: 5)]])
        let expectedStillAsleep: Double? = nil
        let expectedWokenEarly: Double? = 6

        let actualStillAsleep = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: stillAsleep)
            .examples.first?.features.health.sleepHours
        let actualWokenEarly = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: wokenEarly)
            .examples.first?.features.health.sleepHours

        #expect(actualStillAsleep == expectedStillAsleep)
        #expect(actualWokenEarly == expectedWokenEarly)
    }

    // The watch's stages, 23:00 to 01:00 and 01:10 to 07:00, and the phone's record of 22:30 to 06:30
    // over them: one night from 22:30 to 07:00, overlaps counted once, read at noon.
    @Test func stagesAndAnotherDevicesRecordOfOneNightAreOneSessionOverlapsCountedOnce() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let hour = midnight.addingTimeInterval(12 * 3_600)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func asleep(fromMinutesAfterMidnight start: Double, to end: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(start * 60), end: midnight.addingTimeInterval(end * 60), value: 1)
        }
        let health = HealthSamples([.sleep: [
            asleep(fromMinutesAfterMidnight: -60, to: 60),
            asleep(fromMinutesAfterMidnight: 70, to: 180),
            asleep(fromMinutesAfterMidnight: 180, to: 420),
            asleep(fromMinutesAfterMidnight: -90, to: 390)
        ]])
        let expected = 8.5

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.sleepHours
        #expect(actual == expected)
    }

    // A night of 7 hours, then a nap of an hour at 14:00 and one of 2 hours at 16:30: at 20:00 the
    // night is the main sleep, though the naps came after it.
    @Test func aNapAfterTheNightDoesNotStandForIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let hour = midnight.addingTimeInterval(20 * 3_600)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func asleep(fromHoursAfterMidnight start: Double, to end: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(start * 3_600), end: midnight.addingTimeInterval(end * 3_600), value: 1)
        }
        let health = HealthSamples([.sleep: [
            asleep(fromHoursAfterMidnight: 0, to: 7),
            asleep(fromHoursAfterMidnight: 14, to: 15),
            asleep(fromHoursAfterMidnight: 16.5, to: 18.5)
        ]])
        let expected: Double = 7

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.sleepHours
        #expect(actual == expected)
    }

    // 23:00 to 02:00, then back to sleep: at 03:50, less than 2 hours later, one night of 6 hours
    // and 10 minutes; at 04:00, exactly 2 hours later, two sessions, the longer 3 hours and 10
    // minutes. Read at noon.
    @Test func aBreakUnderTwoHoursJoinsTheNightAndOneOfTwoHoursSplitsIt() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let hour = midnight.addingTimeInterval(12 * 3_600)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func asleep(fromMinutesAfterMidnight start: Double, to end: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(start * 60), end: midnight.addingTimeInterval(end * 60), value: 1)
        }
        let joined = HealthSamples([.sleep: [asleep(fromMinutesAfterMidnight: -60, to: 120), asleep(fromMinutesAfterMidnight: 230, to: 420)]])
        let split = HealthSamples([.sleep: [asleep(fromMinutesAfterMidnight: -60, to: 120), asleep(fromMinutesAfterMidnight: 240, to: 430)]])
        let expectedJoined = 370.0 / 60
        let expectedSplit = 190.0 / 60

        let actualJoined = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: joined)
            .examples.first?.features.health.sleepHours
        let actualSplit = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: split)
            .examples.first?.features.health.sleepHours

        #expect(actualJoined == expectedJoined)
        #expect(actualSplit == expectedSplit)
    }

    // A session that ended exactly 18 hours before the hour is out; a second later, in.
    @Test func aSessionCountsWhenItEndedLessThanEighteenHoursBeforeTheHour() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func asleep(endingSecondsBefore offset: TimeInterval) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(-offset - 7 * 3_600), end: hour.addingTimeInterval(-offset), value: 1)
        }
        let eighteenHours = HealthSamples([.sleep: [asleep(endingSecondsBefore: 18 * 3_600)]])
        let aSecondLater = HealthSamples([.sleep: [asleep(endingSecondsBefore: 18 * 3_600 - 1)]])
        let expectedEighteenHours: Double? = nil
        let expectedASecondLater: Double? = 7

        let actualEighteenHours = try TrainingSet(
            entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: eighteenHours
        )
            .examples.first?.features.health.sleepHours
        let actualASecondLater = try TrainingSet(
            entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: aSecondLater
        )
            .examples.first?.features.health.sleepHours

        #expect(actualEighteenHours == expectedEighteenHours)
        #expect(actualASecondLater == expectedASecondLater)
    }

    // Stages of 23:00 to 03:00 ended by 04:00, but a stage of 03:30 to 07:00 under way then joins
    // them: the night isn't over, so 04:00 reads the session before it, 3 hours that ended at 13:00,
    // not the 4 hours of stages. A night of 5 hours that ended at the hour itself is over.
    @Test func aSessionUnderWayAtTheHourDoesNotCountAndOneEndedAtItDoes() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_465_600)
        let hour = midnight.addingTimeInterval(4 * 3_600)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func asleep(fromHoursAfterMidnight start: Double, to end: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(start * 3_600), end: midnight.addingTimeInterval(end * 3_600), value: 1)
        }
        let underWay = HealthSamples([.sleep: [
            asleep(fromHoursAfterMidnight: -14, to: -11),
            asleep(fromHoursAfterMidnight: -1, to: 3),
            asleep(fromHoursAfterMidnight: 3.5, to: 7)
        ]])
        let endedAtTheHour = HealthSamples([.sleep: [asleep(fromHoursAfterMidnight: -14, to: -11), asleep(fromHoursAfterMidnight: -1, to: 4)]])
        let expectedUnderWay: Double? = 3
        let expectedEndedAtTheHour: Double? = 5

        let actualUnderWay = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: underWay)
            .examples.first?.features.health.sleepHours
        let actualEndedAtTheHour = try TrainingSet(
            entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: endedAtTheHour
        )
            .examples.first?.features.health.sleepHours

        #expect(actualUnderWay == expectedUnderWay)
        #expect(actualEndedAtTheHour == expectedEndedAtTheHour)
    }

    // A record begun after the hour isn't known then, so it neither counts nor keeps the night
    // before it from being over. Nothing recorded reads none.
    @Test func aRecordBegunAfterTheHourIsNotKnownAndNoRecordsReadNone() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let later = HealthSamples([.sleep: [
            HealthSample(start: hour.addingTimeInterval(-5 * 3_600), end: hour.addingTimeInterval(-3_600), value: 1),
            HealthSample(start: hour.addingTimeInterval(60), end: hour.addingTimeInterval(3_600), value: 1)
        ]])
        let none = HealthSamples([.steps: [HealthSample(start: hour.addingTimeInterval(-3_600), end: hour, value: 40)]])
        let expectedLater: Double? = 4
        let expectedNone: Double? = nil

        let actualLater = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: later)
            .examples.first?.features.health.sleepHours
        let actualNone = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: none)
            .examples.first?.features.health.sleepHours

        #expect(actualLater == expectedLater)
        #expect(actualNone == expectedNone)
    }

    // A record of 00:00 to 10:00 holds another of 08:00 to 09:00, and one of 22:30 to 23:30 came
    // half an hour before the first: one session of 11 hours, read at noon, as the break is measured
    // from the earliest start of the records after it, not the latest record's.
    @Test func aRecordInsideALongerOneDoesNotCutTheSessionShort() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let hour = midnight.addingTimeInterval(12 * 3_600)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func asleep(fromMinutesAfterMidnight start: Double, to end: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(start * 60), end: midnight.addingTimeInterval(end * 60), value: 1)
        }
        let health = HealthSamples([.sleep: [
            asleep(fromMinutesAfterMidnight: -90, to: -30),
            asleep(fromMinutesAfterMidnight: 0, to: 600),
            asleep(fromMinutesAfterMidnight: 480, to: 540)
        ]])
        let expected: Double = 11

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.sleepHours
        #expect(actual == expected)
    }
}

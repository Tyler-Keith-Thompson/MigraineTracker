import BarometerService
import Foundation
import HealthService
import PressureHistory
import Testing
import TrainingSetModule

// Hand-worked dose features, each at one hour, 2026-12-16 12:00 UTC, which has a weather reading. A
// dose counts from when it was taken, and none after the hour counts; a dose taken as needed counts
// only from the label's horizon (24 hours unless given) before the hour back. See
// TrainingSetMedicationPropertyTests.swift for the naive reference.
@Suite
struct TrainingSetMedicationTests {
    @Test func theDosesFromARemindersCountOverTheDayUpToTheHourAndThoseAsNeededOverTheMonthBeforeThat() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func dose(hoursAfter offset: Double, _ scheduleType: MedicationDose.ScheduleType) -> MedicationDose {
            MedicationDose(date: hour.addingTimeInterval(offset * 3_600), scheduleType: scheduleType)
        }
        // From a reminder: 25 hours before is out of the day, 23 hours before, an hour before and at
        // the hour are in, an hour after is out. As needed: 2 hours before is too close, exactly 24
        // hours before, 30 hours before and 30 days and 23 hours before are in, 31 days before is out.
        let health = HealthSamples(medicationDoses: [
            dose(hoursAfter: -25, .schedule),
            dose(hoursAfter: -23, .schedule),
            dose(hoursAfter: -1, .schedule),
            dose(hoursAfter: 0, .schedule),
            dose(hoursAfter: 1, .schedule),
            dose(hoursAfter: -2, .asNeeded),
            dose(hoursAfter: -24, .asNeeded),
            dose(hoursAfter: -30, .asNeeded),
            dose(hoursAfter: -31 * 24 + 1, .asNeeded),
            dose(hoursAfter: -31 * 24, .asNeeded)
        ])
        let expected = TrainingExample.HealthFeatures(
            scheduledDoses: 3,
            hoursSinceScheduledDose: 0,
            asNeededDoses: 3,
            hoursSinceAsNeededDose: 24
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
    }

    // The doses were read, so the counts are 0 rather than missing; with none before, no hours since.
    @Test func dosesTakenOnlyAfterTheHourCountZeroWithNoHoursSince() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let health = HealthSamples(medicationDoses: [
            MedicationDose(date: hour.addingTimeInterval(1), scheduleType: .schedule),
            MedicationDose(date: hour.addingTimeInterval(1), scheduleType: .asNeeded),
            MedicationDose(date: hour.addingTimeInterval(20 * 3_600), scheduleType: .asNeeded)
        ])
        let expected = TrainingExample.HealthFeatures(scheduledDoses: 0, asNeededDoses: 0)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
    }

    // The leak the 24 hours keep out: a dose for an attack already starting.
    @Test func aDoseTakenAsNeededInTheDayBeforeTheHourIsNotCounted() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let health = HealthSamples(medicationDoses: [
            MedicationDose(date: hour, scheduleType: .asNeeded),
            MedicationDose(date: hour.addingTimeInterval(-3_600), scheduleType: .asNeeded),
            MedicationDose(date: hour.addingTimeInterval(-24 * 3_600 + 1), scheduleType: .asNeeded)
        ])

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual.asNeededDoses == 0)
        #expect(actual.hoursSinceAsNeededDose == nil)
    }

    @Test func theHoursSinceADoseFromARemindersReachBackUnder72Hours() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let within = HealthSamples(medicationDoses: [
            MedicationDose(date: hour.addingTimeInterval(-72 * 3_600 + 1_800), scheduleType: .schedule)
        ])
        let atTheEdge = HealthSamples(medicationDoses: [
            MedicationDose(date: hour.addingTimeInterval(-72 * 3_600), scheduleType: .schedule)
        ])
        let expectedWithin = TrainingExample.HealthFeatures(scheduledDoses: 0, hoursSinceScheduledDose: 71.5, asNeededDoses: 0)
        let expectedAtTheEdge = TrainingExample.HealthFeatures(scheduledDoses: 0, asNeededDoses: 0)

        let sutWithin = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: within)
        let sutAtTheEdge = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: atTheEdge)

        let actualWithin = try #require(sutWithin.examples.first).features.health
        let actualAtTheEdge = try #require(sutAtTheEdge.examples.first).features.health
        #expect(actualWithin == expectedWithin)
        #expect(actualAtTheEdge == expectedAtTheEdge)
    }

    @Test func theLatestDoseOfEachGroupGivesItsHours() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        // In no order, as Health gives them.
        let health = HealthSamples(medicationDoses: [
            MedicationDose(date: hour.addingTimeInterval(-50 * 3_600), scheduleType: .asNeeded),
            MedicationDose(date: hour.addingTimeInterval(-6 * 3_600), scheduleType: .schedule),
            MedicationDose(date: hour.addingTimeInterval(-36 * 3_600), scheduleType: .asNeeded),
            MedicationDose(date: hour.addingTimeInterval(-18 * 3_600), scheduleType: .schedule),
            MedicationDose(date: hour.addingTimeInterval(-36 * 3_600), scheduleType: .asNeeded)
        ])
        let expected = TrainingExample.HealthFeatures(
            scheduledDoses: 2,
            hoursSinceScheduledDose: 6,
            asNeededDoses: 3,
            hoursSinceAsNeededDose: 36
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
    }

    // Refused, unavailable, no medication shared, or a failed read: the doses weren't read.
    @Test func withTheDosesNotReadEveryDoseFeatureIsMissing() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let health = HealthSamples([.steps: [HealthSample(start: hour.addingTimeInterval(-3_600), end: hour, value: 900)]])

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual.scheduledDoses == nil)
        #expect(actual.hoursSinceScheduledDose == nil)
        #expect(actual.asNeededDoses == nil)
        #expect(actual.hoursSinceAsNeededDose == nil)
        #expect(actual.steps == 900)
    }

    // Read, and none taken: the person shares medications and took none, which the counts say.
    @Test func withTheDosesReadAndNoneTakenTheCountsAreZeroAndTheHoursSinceMissing() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let health = HealthSamples(medicationDoses: [])
        let expected = TrainingExample.HealthFeatures(scheduledDoses: 0, asNeededDoses: 0)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
    }

    // With a 48-hour horizon, the hour 26 hours after a dose taken as needed (4 hours before the
    // start it was taken for, 30 hours after the dose) has a label that covers that start, so the
    // dose doesn't count there, where a day's guard would count it. The hour 48 hours after the
    // dose counts it.
    @Test func aDoseTakenAsNeededInsideALongerHorizonBeforeTheHourIsNotCounted() throws {
        let start = Date(timeIntervalSince1970: 1_797_422_400)
        let dose = start.addingTimeInterval(-30 * 3_600)
        let covering = dose.addingTimeInterval(26 * 3_600)
        let past = dose.addingTimeInterval(48 * 3_600)
        let entries = [covering, past].map { hour in
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        }
        let health = HealthSamples(medicationDoses: [MedicationDose(date: dose, scheduleType: .asNeeded)])
        let expectedCovering = TrainingExample.HealthFeatures(scheduledDoses: 0, asNeededDoses: 0)
        let expectedPast = TrainingExample.HealthFeatures(scheduledDoses: 0, asNeededDoses: 1, hoursSinceAsNeededDose: 48)

        let sut = try TrainingSet(
            entries: entries,
            migraineStarts: [start],
            hours: covering ..< past.addingTimeInterval(1),
            horizonInHours: 48,
            health: health
        )

        let actualCovering = try #require(sut.examples.first { $0.hour == covering })
        let actualPast = try #require(sut.examples.first { $0.hour == past })
        #expect(actualCovering.label == true)
        #expect(actualCovering.features.health == expectedCovering)
        #expect(actualPast.features.health == expectedPast)
    }

    // A month of doses taken as needed and a day before that: the look-back that reads Health for
    // the training must reach them all.
    @Test func theHealthLookBackReachesTheOldestDoseAnExampleReads() {
        let oldestRead: TimeInterval = 31 * 24 * 60 * 60

        let actual = TrainingSet.healthLookBack

        #expect(actual >= oldestRead)
    }
}

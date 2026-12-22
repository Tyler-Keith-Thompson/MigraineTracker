import BarometerService
import Foundation
import HealthService
import PressureHistory
import Testing
import TrainingSetModule

// Hand-worked Health features, each at one hour, 2026-12-16 12:00 UTC, which has a weather reading.
// A measurement counts once it ended and a record of a day or a moment once it started; nothing
// after the hour counts. See TrainingSetHealthPropertyTests.swift for the naive reference.
@Suite
struct TrainingSetHealthTests {
    @Test func theStepsAreTheHoursThatEndedInTheDayUpToTheHourAndNoneAfterIt() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func bucket(endingHoursAfter offset: Int, steps: Double) -> HealthSample {
            HealthSample(
                start: hour.addingTimeInterval(Double(offset - 1) * 3_600),
                end: hour.addingTimeInterval(Double(offset) * 3_600),
                value: steps
            )
        }
        // Ending exactly a day before: out. Ending an hour later, and at the hour: in. Ending an hour
        // after it: out.
        let health = HealthSamples([.steps: [
            bucket(endingHoursAfter: -24, steps: 100),
            bucket(endingHoursAfter: -23, steps: 200),
            bucket(endingHoursAfter: 0, steps: 300),
            bucket(endingHoursAfter: 1, steps: 400)
        ]])
        let expected: Double = 500

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.steps
        #expect(actual == expected)
    }

    // The water is read for a person who keeps a water log: logged on 5 of the 7 days before, too few
    // for a usual.
    @Test func eachAmountOfTheDayIsItsOwnKindsSum() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func hours(_ values: [Double]) -> [HealthSample] {
            values.enumerated().map { index, value in
                HealthSample(
                    start: hour.addingTimeInterval(Double(-index - 1) * 3_600),
                    end: hour.addingTimeInterval(Double(-index) * 3_600),
                    value: value
                )
            }
        }
        let earlierWater: [HealthSample] = (1 ... 5).map { (day: Int) -> HealthSample in
            let end: Date = hour.addingTimeInterval(Double(-24 * day - 6) * 3_600)
            return HealthSample(start: end.addingTimeInterval(-3_600), end: end, value: 100)
        }
        let health = HealthSamples([
            .steps: hours([1_000, 2_000]),
            .exerciseTime: hours([20, 15]),
            .timeInDaylight: hours([30, 45]),
            .caffeine: hours([95, 64]),
            .alcoholicBeverages: hours([1, 2]),
            .water: hours([250, 500]) + earlierWater,
            .environmentalAudioExposure: hours([60, 70, 80])
        ])
        let expected = TrainingExample.HealthFeatures(
            steps: 3_000,
            exerciseMinutes: 35,
            environmentalAudioExposure: 70,
            daylightMinutes: 75,
            caffeine: 159,
            alcoholicBeverages: 3,
            water: 750
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
    }

    // The latest in the day before, the lowest of two at the same moment, less the latest in the day
    // before that; the one after the hour doesn't count.
    @Test func aLevelIsTheLatestValueOfTheDayAndItsChangeFromTheLatestOfTheDayBefore() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func bucket(endingHoursAfter offset: Int, _ value: Double) -> HealthSample {
            HealthSample(
                start: hour.addingTimeInterval(Double(offset - 1) * 3_600),
                end: hour.addingTimeInterval(Double(offset) * 3_600),
                value: value
            )
        }
        let health = HealthSamples([.restingHeartRate: [
            bucket(endingHoursAfter: -30, 60),
            bucket(endingHoursAfter: -26, 63),
            bucket(endingHoursAfter: -2, 55),
            bucket(endingHoursAfter: -1, 58),
            bucket(endingHoursAfter: -1, 52),
            bucket(endingHoursAfter: 1, 99)
        ]])
        let expected = TrainingExample.HealthLevelFeatures(level: 52, twentyFourHourChange: -11)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.restingHeartRate
        #expect(actual == expected)
    }

    @Test func aLevelWithNothingTheDayBeforeHasNoChangeAndOneWithNothingInTheDayIsMissing() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let health = HealthSamples([
            .heartRateVariability: [HealthSample(start: hour.addingTimeInterval(-7_200), end: hour.addingTimeInterval(-3_600), value: 48)],
            .respiratoryRate: [HealthSample(start: hour.addingTimeInterval(-30 * 3_600), end: hour.addingTimeInterval(-29 * 3_600), value: 15)]
        ])
        let expectedVariability = TrainingExample.HealthLevelFeatures(level: 48, twentyFourHourChange: nil)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual.heartRateVariability == expectedVariability)
        #expect(actual.respiratoryRate == nil)
    }

    @Test func eachLevelIsItsOwnKinds() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func last(_ value: Double) -> [HealthSample] {
            [HealthSample(start: hour.addingTimeInterval(-3_600), end: hour, value: value)]
        }
        let health = HealthSamples([
            .heartRateVariability: last(41),
            .restingHeartRate: last(57),
            .respiratoryRate: last(14),
            .oxygenSaturation: last(97),
            .wristTemperature: last(35.2)
        ])
        let expected = TrainingExample.HealthFeatures(
            heartRateVariability: TrainingExample.HealthLevelFeatures(level: 41, twentyFourHourChange: nil),
            restingHeartRate: TrainingExample.HealthLevelFeatures(level: 57, twentyFourHourChange: nil),
            respiratoryRate: TrainingExample.HealthLevelFeatures(level: 14, twentyFourHourChange: nil),
            oxygenSaturation: TrainingExample.HealthLevelFeatures(level: 97, twentyFourHourChange: nil),
            wristTemperature: TrainingExample.HealthLevelFeatures(level: 35.2, twentyFourHourChange: nil)
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
    }

    // A log at the hour itself counts; one a minute after doesn't.
    @Test func theMoodIsTheLatestLogInTheDayTheLowestOfThoseAtOneMoment() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func log(secondsAfter offset: TimeInterval, _ valence: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(offset), end: hour.addingTimeInterval(offset), value: valence)
        }
        let earlier = HealthSamples([
            .stateOfMind: [
                log(secondsAfter: -5 * 3_600, 0.5),
                log(secondsAfter: -3_600, 0.3),
                log(secondsAfter: -3_600, -0.2),
                log(secondsAfter: 60, 0.9)
            ]
        ])
        let atTheHour = HealthSamples([.stateOfMind: [log(secondsAfter: -3_600, 0.3), log(secondsAfter: 0, 0.1)]])
        let expectedEarlier = -0.2
        let expectedAtTheHour = 0.1

        let actualEarlier = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: earlier)
            .examples.first?.features.health.stateOfMindValence
        let actualAtTheHour = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: atTheHour)
            .examples.first?.features.health.stateOfMindValence

        #expect(actualEarlier == expectedEarlier)
        #expect(actualAtTheHour == expectedAtTheHour)
    }

    // Counted from when each started: one that started 25 hours before, or after the hour, doesn't
    // count, though it may still run, and says the person keeps track; a symptom with none is
    // missing.
    @Test func eachSymptomIsCountedOverTheDayFromWhenItStarted() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func noted(fromHoursAfter start: Int) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(Double(start) * 3_600), end: hour.addingTimeInterval(Double(start + 2) * 3_600), value: 1)
        }
        let health = HealthSamples([
            .nausea: [noted(fromHoursAfter: -23), noted(fromHoursAfter: -1), noted(fromHoursAfter: -25), noted(fromHoursAfter: 1)],
            .fatigue: [noted(fromHoursAfter: -4)],
            .appetiteChanges: [noted(fromHoursAfter: -6), noted(fromHoursAfter: -5), noted(fromHoursAfter: -4)],
            .moodChanges: [noted(fromHoursAfter: -2)]
        ])
        let expected = TrainingExample.HealthFeatures(
            nausea: 2, fatigue: 1, appetiteChanges: 3, moodChanges: 1, symptoms: TrainingExample.HealthSymptomFeatures(keepsTrack: true)
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
        #expect(actual.dizziness == nil)
    }

    // Flow on three days in a row from three days before: one period, which started at the first,
    // three and a half days before noon; none yet today.
    @Test func theDaysSinceThePeriodStartedCountFromTheFirstFlowAfterAGapAndTodayHasNoFlowYet() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func flow(onDaysAfter day: Int, _ value: Double = 1) -> HealthSample {
            HealthSample(
                start: midnight.addingTimeInterval(Double(day) * 86_400),
                end: midnight.addingTimeInterval(Double(day + 1) * 86_400),
                value: value
            )
        }
        let health = HealthSamples([.menstrualFlow: [flow(onDaysAfter: -2), flow(onDaysAfter: -3), flow(onDaysAfter: -1), flow(onDaysAfter: -40)]])
        let expected = TrainingExample.HealthFeatures(menstrualFlowToday: false, daysSincePeriodStarted: 3.5)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
    }

    // Flow counts from its start, so a record two days after the one before it is the same period
    // and one a second later starts another. Noon, with flow four days before and two days after it,
    // then four days before and two days and a second after it.
    @Test func flowTwoDaysAfterTheFlowBeforeItIsThePeriodStillAndASecondLaterStartsAnother() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func flow(startingSecondsAfterMidnight offset: TimeInterval) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(offset), end: midnight.addingTimeInterval(offset + 3_600), value: 1)
        }
        let twoDaysApart = HealthSamples([.menstrualFlow: [
            flow(startingSecondsAfterMidnight: -4 * 86_400),
            flow(startingSecondsAfterMidnight: -2 * 86_400)
        ]])
        let moreThanTwoDaysApart = HealthSamples([.menstrualFlow: [
            flow(startingSecondsAfterMidnight: -4 * 86_400),
            flow(startingSecondsAfterMidnight: -2 * 86_400 + 1)
        ]])
        let expectedTwoDaysApart = 4.5
        let expectedMoreThanTwoDaysApart = 215_999.0 / 86_400
        let hours = hour ..< hour.addingTimeInterval(1)

        let sameSet = try TrainingSet(entries: entries, migraineStarts: [], hours: hours, health: twoDaysApart)
        let nextSet = try TrainingSet(entries: entries, migraineStarts: [], hours: hours, health: moreThanTwoDaysApart)
        let actualTwoDaysApart = try #require(sameSet.examples.first).features.health.daysSincePeriodStarted
        let actualMoreThanTwoDaysApart = try #require(nextSet.examples.first).features.health.daysSincePeriodStarted

        #expect(actualTwoDaysApart == expectedTwoDaysApart)
        #expect(actualMoreThanTwoDaysApart == expectedMoreThanTwoDaysApart)
    }

    @Test func flowRecordedTodayBeforeTheHourIsFlowTodayAndStartsAPeriodAfterAGap() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let health = HealthSamples([.menstrualFlow: [
            HealthSample(start: midnight, end: midnight.addingTimeInterval(86_400), value: 1),
            HealthSample(start: midnight.addingTimeInterval(-30 * 86_400), end: midnight.addingTimeInterval(-29 * 86_400), value: 1)
        ]])
        let expected = TrainingExample.HealthFeatures(menstrualFlowToday: true, daysSincePeriodStarted: 0.5)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
    }

    // A record of no flow ten days before says the person keeps track: no flow today, and no
    // period to count from. Flow recorded after the hour, though on the same day, isn't known yet.
    @Test func aRecordOfNoFlowBeforeTheDayIsNoFlowTodayAndFlowAfterTheHourIsNotYetKnown() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let noFlowBefore = HealthSample(start: midnight.addingTimeInterval(-10 * 86_400), end: midnight.addingTimeInterval(-9 * 86_400), value: 0)
        let noFlow = HealthSamples([.menstrualFlow: [noFlowBefore]])
        let later = HealthSamples([
            .menstrualFlow: [
                noFlowBefore,
                HealthSample(start: hour.addingTimeInterval(3_600), end: midnight.addingTimeInterval(86_400), value: 1)
            ]
        ])
        let expectedNoFlow = TrainingExample.HealthFeatures(menstrualFlowToday: false)
        let expectedLater = TrainingExample.HealthFeatures(menstrualFlowToday: false)

        let actualNoFlow = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: noFlow)
            .examples.first?.features.health
        let actualLater = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: later)
            .examples.first?.features.health

        #expect(actualNoFlow == expectedNoFlow)
        #expect(actualLater == expectedLater)
    }

    // Whether the person keeps track is read from the 60 days before the day alone, so a day's own
    // record, of flow or of none, never decides whether it has an answer: with nothing before it,
    // a flow day and a day with a record of no flow both have none. A record 60 days before the
    // day's start is out; a second later, in.
    @Test func whetherTheDayHasAnAnswerTurnsOnTheSixtyDaysBeforeItAloneNeverOnItsOwnRecord() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func record(startingSecondsAfterMidnight offset: TimeInterval, _ value: Double) -> HealthSample {
            HealthSample(start: midnight.addingTimeInterval(offset), end: midnight.addingTimeInterval(offset + 3_600), value: value)
        }
        let flowAlone = HealthSamples([.menstrualFlow: [record(startingSecondsAfterMidnight: 0, 1)]])
        let noFlowAlone = HealthSamples([.menstrualFlow: [record(startingSecondsAfterMidnight: 0, 0)]])
        let sixtyDays = HealthSamples([.menstrualFlow: [
            record(startingSecondsAfterMidnight: -60 * 86_400, 0),
            record(startingSecondsAfterMidnight: 0, 1)
        ]])
        let aSecondLater = HealthSamples([.menstrualFlow: [
            record(startingSecondsAfterMidnight: -60 * 86_400 + 1, 0),
            record(startingSecondsAfterMidnight: 0, 1)
        ]])
        let expected: [Bool?] = [nil, nil, nil, true]

        let actual = try [flowAlone, noFlowAlone, sixtyDays, aSecondLater].map { health in
            try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)
                .examples.first?.features.health.menstrualFlowToday
        }

        #expect(actual == expected)
    }

    // Exactly 60 days counts; a day more doesn't, and then no record says the person keeps track.
    @Test func theDaysSinceThePeriodStartedReachSixtyAndNoFurther() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let sixty = HealthSamples([
            .menstrualFlow: [HealthSample(
                start: hour.addingTimeInterval(-60 * 86_400),
                end: hour.addingTimeInterval(-59 * 86_400),
                value: 1
            )]
        ])
        let sixtyOne = HealthSamples([
            .menstrualFlow: [HealthSample(
                start: hour.addingTimeInterval(-61 * 86_400),
                end: hour.addingTimeInterval(-60 * 86_400),
                value: 1
            )]
        ])
        let expectedSixty = TrainingExample.HealthFeatures(menstrualFlowToday: false, daysSincePeriodStarted: 60)
        let expectedSixtyOne = TrainingExample.HealthFeatures()

        let actualSixty = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: sixty)
            .examples.first?.features.health
        let actualSixtyOne = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: sixtyOne)
            .examples.first?.features.health

        #expect(actualSixty == expectedSixty)
        #expect(actualSixtyOne == expectedSixtyOne)
    }

    // The hour's day is the calendar's: in New York, 12:00 UTC is 07:00 and the day began at 05:00
    // UTC, so flow from 04:00 UTC is yesterday's there and today's in GMT. A record of no flow ten
    // days before says the person keeps track in both.
    @Test func todayIsTheHoursDayInTheCalendarGiven() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        var newYork = Calendar(identifier: .gregorian)
        newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let health = HealthSamples([
            .menstrualFlow: [
                HealthSample(start: hour.addingTimeInterval(-10 * 86_400), end: hour.addingTimeInterval(-10 * 86_400 + 3_600), value: 0),
                HealthSample(start: hour.addingTimeInterval(-8 * 3_600), end: hour.addingTimeInterval(-7 * 3_600), value: 1)
            ]
        ])
        let expectedGMT: Bool? = true
        let expectedNewYork: Bool? = false

        let actualGMT = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)
            .examples.first?.features.health.menstrualFlowToday
        let actualNewYork = try TrainingSet(
            entries: entries,
            migraineStarts: [],
            hours: hour ..< hour.addingTimeInterval(1),
            calendar: newYork,
            health: health
        )
            .examples.first?.features.health.menstrualFlowToday

        #expect(actualGMT == expectedGMT)
        #expect(actualNewYork == expectedNewYork)
    }

    @Test func aSampleThatIsNotAFiniteNumberOrEndsBeforeItStartsDoesNotCount() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let health = HealthSamples([
            .steps: [
                HealthSample(start: hour.addingTimeInterval(-3_600), end: hour, value: .nan),
                HealthSample(start: hour.addingTimeInterval(-7_200), end: hour.addingTimeInterval(-3_600), value: .infinity),
                HealthSample(start: hour.addingTimeInterval(-3_600), end: hour.addingTimeInterval(-7_200), value: 300),
                HealthSample(start: hour.addingTimeInterval(-10_800), end: hour.addingTimeInterval(-7_200), value: 40)
            ],
            .water: [HealthSample(start: hour.addingTimeInterval(-3_600), end: hour, value: -.infinity)]
        ])
        let expected = TrainingExample.HealthFeatures(steps: 40)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
    }

    @Test func withNoHealthSamplesEveryHealthFeatureIsMissingAndTheExamplesAreThePressuresAlone() throws {
        let midnight = Date(timeIntervalSince1970: 1_797_379_200)
        let entries = (0 ..< 48).map { hour in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_010 + Double(hour % 5), unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(hour) * 3_600),
                source: .weather
            ))
        }
        let hours = midnight.addingTimeInterval(24 * 3_600) ..< midnight.addingTimeInterval(48 * 3_600)
        let starts = [midnight.addingTimeInterval(30 * 3_600)]
        let empty = HealthSamples(Dictionary(uniqueKeysWithValues: HealthDataType.allCases.map { ($0, [HealthSample]()) }))
        let expected = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours)

        let actual = try TrainingSet(entries: entries, migraineStarts: starts, hours: hours, health: empty)

        #expect(actual == expected)
        #expect(actual.examples.allSatisfy { $0.features.health == TrainingExample.HealthFeatures() })
    }
}

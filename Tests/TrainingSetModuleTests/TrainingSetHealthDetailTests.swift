import BarometerService
import Foundation
import HealthService
import PressureHistory
import Testing
import TrainingSetModule

// Hand-worked Health detail (the symptoms' groups, the cycle, the diet, the vitals, the mind and the
// UV index), each at one hour, 2026-12-16 12:00 UTC, which has a weather reading. A measurement
// counts once it ended and a record of a day or a moment once it started; nothing after the hour
// counts. See TrainingSetHealthPropertyTests.swift for the naive reference and
// TrainingSetSleepDetailTests.swift for the sleep's.
@Suite
struct TrainingSetHealthDetailTests {
    // Each symptom counts in its group once it started in the 24 hours up to the hour: one that
    // started exactly a day before doesn't, nor one after the hour, nor one that started over a day
    // before and ended within it. Those two say the person keeps track.
    @Test func eachSymptomCountsInItsGroupFromItsStartInTheDayUpToTheHour() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func started(hoursAfter offset: Double, lasting length: Double = 1) -> HealthSample {
            HealthSample(
                start: hour.addingTimeInterval(offset * 3_600),
                end: hour.addingTimeInterval((offset + length) * 3_600),
                value: 1
            )
        }
        let health = HealthSamples([
            .runnyNose: [started(hoursAfter: -2)],
            .coughing: [started(hoursAfter: -23)],
            .fever: [started(hoursAfter: -24)],
            .wheezing: [started(hoursAfter: 1)],
            .bloating: [started(hoursAfter: -1)],
            .diarrhea: [started(hoursAfter: -25, lasting: 24)],
            .skippedHeartbeat: [started(hoursAfter: -3)],
            .lowerBackPain: [started(hoursAfter: -4)],
            .hotFlashes: [started(hoursAfter: -5)],
            .acne: [started(hoursAfter: -6)],
            .memoryLapse: [started(hoursAfter: 0)]
        ])
        let expected = TrainingExample.HealthSymptomFeatures(
            respiratory: 2,
            digestive: 1,
            cardiac: 1,
            pain: 1,
            hormonal: 2,
            other: 1,
            keepsTrack: true
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.symptoms
        #expect(actual == expected)
    }

    // A symptom noted in the 60 days before the day up to the hour says the person keeps track: one
    // exactly a day before is in them, one within the day isn't, nor one exactly 61 days before.
    @Test(arguments: [
        (HealthDataType.fatigue, -24.0, true),
        (.fatigue, -23.0, false),
        (.generalizedBodyAche, -61 * 24.0, false),
        (.generalizedBodyAche, -61 * 24.0 + 1, true),
        (.memoryLapse, -100.0, true)
    ])
    func aSymptomNotedInTheSixtyDaysBeforeTheDaySaysThePersonKeepsTrack(type: HealthDataType, hoursAfter: Double, expected: Bool) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let start = hour.addingTimeInterval(hoursAfter * 3_600)
        let health = HealthSamples([type: [HealthSample(start: start, end: start.addingTimeInterval(3_600), value: 1)]])

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.symptoms.keepsTrack
        #expect(actual == expected)
    }

    // A positive test counts within the 2 days up to the hour, and whether one was taken answers
    // only for a person who logged a test in the 60 days before those 2; one exactly 2 days before
    // is in the 60 and not in the 2. The latest mucus of the day; the bleeding and the activity
    // counted.
    @Test(arguments: [
        ([-10.0, -1.0], [0.0, 1.0], true as Bool?),
        ([-1.0], [1.0], nil),
        ([-2.0], [1.0], false),
        ([-62.0], [0.0], nil),
        ([-61.5, -0.5], [0.0, 0.0], false)
    ])
    func anOvulationTestIsPositiveWithinTwoDaysForAPersonWhoTestsAndTheRestOfTheCycleIsTheDays(
        daysAfter: [Double],
        values: [Double],
        expectedPositive: Bool?
    ) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func moment(hoursAfter offset: Double, _ value: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(offset * 3_600), end: hour.addingTimeInterval(offset * 3_600), value: value)
        }
        let health = HealthSamples([
            .ovulationTestResult: zip(daysAfter, values).map { moment(hoursAfter: $0 * 24, $1) },
            .cervicalMucusQuality: [moment(hoursAfter: -20, 2), moment(hoursAfter: -3, 4), moment(hoursAfter: 1, 5)],
            .intermenstrualBleeding: [moment(hoursAfter: -5, 1)],
            .sexualActivity: [moment(hoursAfter: -30, 1), moment(hoursAfter: -9, 1), moment(hoursAfter: -2, 1)]
        ])
        let expected = TrainingExample.HealthCycleFeatures(
            ovulationTestPositive: expectedPositive,
            cervicalMucusQuality: 4,
            intermenstrualBleeding: 1,
            sexualActivity: 2
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.cycle
        #expect(actual == expected)
    }

    // Under a contraceptive, pregnant or lactating while a record begun by the hour still runs at
    // it, though a shorter one began later and ended; one that ended in the 60 days before says
    // not; one that ended earlier, or begins after the hour, says nothing.
    @Test func aStateIsTrueWhileItsRecordRunsFalseWithinSixtyDaysOfItsEndAndUnknownAfter() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func span(daysAfter start: Double, through end: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(start * 86_400), end: hour.addingTimeInterval(end * 86_400), value: 1)
        }
        let health = HealthSamples([
            .contraceptive: [span(daysAfter: -90, through: 0), span(daysAfter: -30, through: -29)],
            .pregnancy: [span(daysAfter: -300, through: -59), span(daysAfter: 0.5, through: 2)],
            .lactation: [span(daysAfter: -200, through: -60)]
        ])
        let expected = TrainingExample.HealthCycleFeatures(contraceptive: true, pregnant: false, lactating: nil)

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.cycle
        #expect(actual == expected)
    }

    // The day's energy against the median of 7 days of 2,000 kcal; the sugar logged today alone has
    // no usual, nor the sodium logged on 6 days; the hours since food from the latest of any kind
    // that ended by the hour.
    @Test func eachAmountEatenIsTheDaysSumAgainstTheUsualAndTheHoursSinceFoodTheLatestOfAny() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func ending(hoursAfter offset: Double, _ value: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval((offset - 1) * 3_600), end: hour.addingTimeInterval(offset * 3_600), value: value)
        }
        let earlierDays = (1 ... 7).map { ending(hoursAfter: Double(-24 * $0 - 6), 2_000) }
        let health = HealthSamples([
            .dietaryEnergy: earlierDays + [ending(hoursAfter: -10, 900), ending(hoursAfter: -2, 1_200)],
            .dietarySugar: [ending(hoursAfter: -2, 45)],
            .dietarySodium: (1 ... 6).map { ending(hoursAfter: Double(-24 * $0 - 6), 2_300) } + [ending(hoursAfter: -3, 1_000)],
            .dietaryProtein: [ending(hoursAfter: -1.5, 30), ending(hoursAfter: 1, 20)]
        ])
        let expected = TrainingExample.HealthDietFeatures(
            energy: TrainingExample.HealthValueFeatures(value: 2_100, fromUsual: 100),
            sugar: TrainingExample.HealthValueFeatures(value: 45, fromUsual: nil),
            sodium: TrainingExample.HealthValueFeatures(value: 1_000, fromUsual: nil),
            protein: TrainingExample.HealthValueFeatures(value: 30, fromUsual: nil),
            hoursSinceFood: 1.5
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.diet
        #expect(actual == expected)
    }

    // One day of food logged isn't a food log kept, so there is no time since food.
    @Test func withoutAFoodLogKeptThereIsNoTimeSinceFood() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let health = HealthSamples([
            .dietaryFat: [HealthSample(start: hour.addingTimeInterval(-25 * 3_600), end: hour.addingTimeInterval(-24 * 3_600), value: 20)]
        ])

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.diet
        #expect(actual == TrainingExample.HealthDietFeatures())
    }

    // Food logged at 06:00 on the days before the hour (12:00 UTC): on 5 of the 7, a kept log, whose
    // gap is read however long it is, up to 48 hours; on 4, none, though food came 2 hours before.
    // The last food 30 hours before reads 30, and none in the 48 hours before reads 48.
    @Test(arguments: [
        (loggedDays: 5, lastFood: 30.0, expected: 30.0 as Double?),
        (loggedDays: 7, lastFood: 2.0, expected: 2.0),
        (loggedDays: 5, lastFood: 54.0, expected: 48.0),
        (loggedDays: 4, lastFood: 2.0, expected: nil)
    ])
    func theTimeSinceFoodIsReadForAKeptFoodLogWhateverTheGapUpToTwoDays(loggedDays: Int, lastFood: Double, expected: Double?) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func ending(hoursAfter offset: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval((offset - 1) * 3_600), end: hour.addingTimeInterval(offset * 3_600), value: 500)
        }
        // Each day's meal is no later than the last food, so the gap is the last food's.
        let days = (1 ... 7).map { Double(-24 * $0 - 6) }.filter { $0 <= -lastFood }.prefix(loggedDays)
        let health = HealthSamples([.dietaryEnergy: days.map(ending) + [ending(hoursAfter: -lastFood)]])

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.diet.hoursSinceFood
        #expect(actual == expected)
    }

    // Water logged on 5 of the 7 days before is a kept log: a day with none reads 0. On 4 it isn't,
    // and the day's water is missing though some was logged.
    @Test(arguments: [(loggedDays: 5, today: 0.0, expected: 0 as Double?), (loggedDays: 4, today: 300, expected: nil)])
    func theWaterIsReadForAKeptWaterLogAndADayWithoutAnyIsZero(loggedDays: Int, today: Double, expected: Double?) throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func ending(hoursAfter offset: Double, _ value: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval((offset - 1) * 3_600), end: hour.addingTimeInterval(offset * 3_600), value: value)
        }
        let days = (1 ... loggedDays).map { ending(hoursAfter: Double(-24 * $0 - 6), 1_500) }
        let health = HealthSamples([.water: days + (today > 0 ? [ending(hoursAfter: -2, today)] : [])])

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.water
        #expect(actual == expected)
    }

    // A day runs from its midnight up to the next: water that ended exactly at the hour's midnight is
    // the hour's day's, so with 4 days before it logged the person keeps no water log.
    @Test func waterEndingAtTheDaysMidnightIsThatDaysNotTheDayBefores() throws {
        // 2026-12-16 12:00 UTC.
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let midnight = hour.addingTimeInterval(-12 * 3_600)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func ending(_ end: Date) -> HealthSample {
            HealthSample(start: end.addingTimeInterval(-3_600), end: end, value: 500)
        }
        let earlierDays = (2 ... 5).map { ending(midnight.addingTimeInterval(Double(-24 * $0 + 8) * 3_600)) }
        let health = HealthSamples([.water: earlierDays + [ending(midnight)]])

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.water
        #expect(actual == nil)
    }

    // The latest blood pressure against the median of 7 days' latest; the glucose's latest and the
    // range between its highest and lowest; the heart rate's highest; the events counted from their
    // end; the VO2 max the latest in 30 days; the effort's mean; the stand time's and the active
    // energy's sums; the body mass's change from the 30 days before the last 30 to them.
    @Test func eachVitalIsReadAsItsKindIs() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func ending(hoursAfter offset: Double, _ value: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval((offset - 1) * 3_600), end: hour.addingTimeInterval(offset * 3_600), value: value)
        }
        let health = HealthSamples([
            .bloodPressureSystolic: (1 ... 7).map { ending(hoursAfter: Double(-24 * $0 - 4), 120) }
                + [ending(hoursAfter: -20, 118), ending(hoursAfter: -1, 131)],
            .bloodPressureDiastolic: [ending(hoursAfter: -1, 85)],
            .bloodGlucose: [ending(hoursAfter: -8, 90), ending(hoursAfter: -4, 140), ending(hoursAfter: -1, 110), ending(hoursAfter: -25, 60)],
            .bodyTemperature: [ending(hoursAfter: -6, 36.8), ending(hoursAfter: -2, 37.2)],
            .walkingHeartRateAverage: [ending(hoursAfter: -3, 101)],
            .heartRate: [ending(hoursAfter: -9, 72), ending(hoursAfter: -5, 155), ending(hoursAfter: -1, 90), ending(hoursAfter: 1, 170)],
            .highHeartRateEvent: [ending(hoursAfter: -5, 1), ending(hoursAfter: -12, 1), ending(hoursAfter: 1, 1)],
            .vo2Max: [ending(hoursAfter: -20 * 24, 40), ending(hoursAfter: -31 * 24, 35)],
            .physicalEffort: [ending(hoursAfter: -5, 2), ending(hoursAfter: -3, 4)],
            .standTime: [ending(hoursAfter: -5, 5), ending(hoursAfter: -3, 10)],
            .activeEnergy: [ending(hoursAfter: -5, 200), ending(hoursAfter: -3, 300)],
            .bodyMass: [ending(hoursAfter: -45 * 24, 69), ending(hoursAfter: -40 * 24, 70), ending(hoursAfter: -2 * 24, 68.5)]
        ])
        let expected = TrainingExample.HealthVitalFeatures(
            systolicBloodPressure: TrainingExample.HealthValueFeatures(value: 131, fromUsual: 11),
            diastolicBloodPressure: TrainingExample.HealthValueFeatures(value: 85, fromUsual: nil),
            bloodGlucose: 110,
            bloodGlucoseRange: 50,
            bodyTemperature: 37.2,
            walkingHeartRate: 101,
            highestHeartRate: 155,
            highHeartRateEvents: 2,
            vo2Max: 40,
            physicalEffort: 3,
            standMinutes: 15,
            activeEnergy: 500,
            bodyMassChange: -1.5
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.vitals
        #expect(actual == expected)
    }

    // A VO2 max older than 30 days, or a body mass on one side of the 30 days alone, is no answer.
    @Test func aVO2MaxPastThirtyDaysAndABodyMassWithoutTheMonthBeforeAreMissing() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func ending(daysAfter offset: Double, _ value: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval(offset * 86_400 - 60), end: hour.addingTimeInterval(offset * 86_400), value: value)
        }
        let health = HealthSamples([
            .vo2Max: [ending(daysAfter: -30, 41)],
            .bodyMass: [ending(daysAfter: -10, 70), ending(daysAfter: -1, 69)]
        ])

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.vitals
        #expect(actual == TrainingExample.HealthVitalFeatures())
    }

    // Each group counts the State of Mind logs of the day that carry it, 0 for a group none does
    // once there is a log, read from the logs alone; mindful minutes summed; the headphones' mean.
    @Test func theMindsGroupsCountTheDaysLogsThatCarryThemAndZeroOnceThereIsOne() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func moment(hoursAfter offset: Double, _ value: Double, _ groups: Set<StateOfMindGroup> = []) -> HealthSample {
            HealthSample(
                start: hour.addingTimeInterval(offset * 3_600),
                end: hour.addingTimeInterval(offset * 3_600),
                value: value,
                stateOfMindGroups: groups
            )
        }
        let health = HealthSamples([
            .stateOfMind: [
                moment(hoursAfter: -3, -0.3, [.tense, .aboutWork]),
                moment(hoursAfter: -8, 0.1, [.tense]),
                moment(hoursAfter: -30, 0, [.aboutWork])
            ],
            .mindfulSession: [moment(hoursAfter: -6, 10), moment(hoursAfter: -2, 5)],
            .headphoneAudioExposure: [moment(hoursAfter: -4, 70), moment(hoursAfter: -2, 80)]
        ])
        let expected = TrainingExample.HealthMindFeatures(
            mindfulMinutes: 15,
            tense: 2,
            irritable: 0,
            low: 0,
            relaxed: 0,
            aboutWork: 1,
            aboutHealth: 0,
            headphoneAudioExposure: 75
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.mind
        #expect(actual == expected)
    }

    @Test func withoutAStateOfMindLogInTheDayEveryGroupIsMissing() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let health = HealthSamples([
            .stateOfMind: [
                HealthSample(
                    start: hour.addingTimeInterval(-25 * 3_600), end: hour.addingTimeInterval(-25 * 3_600), value: 0.2, stateOfMindGroups: [.relaxed]
                )
            ]
        ])

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.mind
        #expect(actual == TrainingExample.HealthMindFeatures())
    }

    @Test func theUVIndexIsTheDaysHighestUpToTheHour() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        func ending(hoursAfter offset: Double, _ value: Double) -> HealthSample {
            HealthSample(start: hour.addingTimeInterval((offset - 1) * 3_600), end: hour.addingTimeInterval(offset * 3_600), value: value)
        }
        let health = HealthSamples([.uvExposure: [
            ending(hoursAfter: -26, 9), ending(hoursAfter: -5, 3), ending(hoursAfter: -3, 7), ending(hoursAfter: 0, 5), ending(hoursAfter: 1, 8)
        ]])
        let expected: Double = 7

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health.uvIndex
        #expect(actual == expected)
    }

    // A person who shares only the first twenty kinds, refusing every kind added since: the detail is
    // missing throughout, never zero, but the time in bed, which the main sleep alone gives, and the
    // rest is as it was.
    @Test func withOnlyTheFirstKindsSharedTheDetailIsMissing() throws {
        let hour = Date(timeIntervalSince1970: 1_797_422_400)
        let entries = [
            PressureHistoryEntry.reading(PressureReading(pressure: Measurement(value: 1_013, unit: .hectopascals), timestamp: hour, source: .weather))
        ]
        let health = HealthSamples([
            .sleep: [HealthSample(start: hour.addingTimeInterval(-13 * 3_600), end: hour.addingTimeInterval(-5 * 3_600), value: 1)],
            .steps: [HealthSample(start: hour.addingTimeInterval(-3_600), end: hour, value: 4_000)],
            .nausea: [HealthSample(start: hour.addingTimeInterval(-3_600), end: hour, value: 1)]
        ])
        let expected = TrainingExample.HealthFeatures(
            sleepHours: 8,
            steps: 4_000,
            nausea: 1,
            sleep: TrainingExample.HealthSleepFeatures(timeInBedHours: 8)
        )

        let sut = try TrainingSet(entries: entries, migraineStarts: [], hours: hour ..< hour.addingTimeInterval(1), health: health)

        let actual = try #require(sut.examples.first).features.health
        #expect(actual == expected)
    }
}

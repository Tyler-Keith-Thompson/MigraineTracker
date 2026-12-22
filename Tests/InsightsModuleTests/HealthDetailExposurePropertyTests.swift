// Property tests: any values of Health's detail give each event read from it the answer a naive
// reference does. Each test is self-contained; see HealthDetailExposureTests.swift for hand-worked
// cases.

import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: Health detail exposure properties", .timeLimit(.minutes(1)))
struct HealthDetailExposurePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Each value is missing a quarter of the time, else a whole number
    // near the thresholds, so the reference's sums and products come out exact. The reference writes
    // each rule out on its own: a level or a change against its threshold, a share of the usual as a
    // product of whole numbers, the clock hour as the whole hour drawn.
    @Test("Any values of Health's detail give the answers the naive reference does", .tags(.randomized))
    func anyValuesMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func draw(_ range: ClosedRange<Int>) -> Double? {
                generator.bernoulli(0.25) ? nil : Double(generator.integer(in: range))
            }
            func count(_ range: ClosedRange<Int>) -> Int? {
                generator.bernoulli(0.25) ? nil : generator.integer(in: range)
            }
            func value(_ range: ClosedRange<Int>, usual: ClosedRange<Int>) -> TrainingExample.HealthValueFeatures? {
                guard let value = draw(range) else { return nil }
                return TrainingExample.HealthValueFeatures(value: value, fromUsual: draw(usual).map { value - $0 })
            }
            let deep = draw(0 ... 12)
            let usualDeep = draw(0 ... 12)
            let clock = draw(0 ... 23)
            let keepsTrack = generator.bernoulli(0.5)
            let health = TrainingExample.HealthFeatures(
                water: draw(0 ... 3_000),
                nausea: count(0 ... 2),
                dizziness: count(0 ... 2),
                fatigue: count(0 ... 2),
                appetiteChanges: count(0 ... 2),
                moodChanges: count(0 ... 2),
                baselines: TrainingExample.HealthBaselines(water: draw(0 ... 3_000)),
                sleep: TrainingExample.HealthSleepFeatures(
                    deepSleepHours: draw(0 ... 12),
                    deepSleepFromUsual: deep.flatMap { deep in usualDeep.map { deep - $0 } },
                    usualDeepSleepHours: usualDeep,
                    bedtimeFromUsual: draw(-3 ... 3),
                    wakeTimeFromUsual: draw(-3 ... 3),
                    breathingDisturbances: value(0 ... 20, usual: 0 ... 15)
                ),
                symptoms: TrainingExample.HealthSymptomFeatures(respiratory: count(1 ... 2), pain: count(1 ... 2), keepsTrack: keepsTrack),
                cycle: TrainingExample.HealthCycleFeatures(ovulationTestPositive: generator.bernoulli(0.25) ? nil : generator.bernoulli(0.5)),
                diet: TrainingExample.HealthDietFeatures(
                    sugar: value(0 ... 200, usual: 0 ... 150),
                    sodium: value(0 ... 5_000, usual: 0 ... 4_000),
                    hoursSinceFood: draw(0 ... 12)
                ),
                vitals: TrainingExample.HealthVitalFeatures(
                    systolicBloodPressure: value(100 ... 160, usual: 100 ... 150),
                    bloodGlucose: draw(50 ... 120),
                    highestHeartRate: draw(60 ... 180),
                    highHeartRateEvents: count(1 ... 3)
                ),
                mind: TrainingExample.HealthMindFeatures(headphoneAudioExposure: draw(60 ... 100)),
                uvIndex: draw(0 ... 11)
            )
            let time = clock.map { clock in
                let angle = 2 * Double.pi * clock / 24
                return TrainingExample.TimeFeatures(
                    hourSine: sin(angle), hourCosine: cos(angle), weekdaySine: 0, weekdayCosine: 1, isWeekend: false, isHoliday: nil
                )
            }
            func pair(_ value: Double?, _ usual: Double?) -> (Double, Double)? {
                guard let value, let usual else { return nil }
                return (value, usual)
            }
            let prodrome = [health.fatigue, health.moodChanges, health.appetiteChanges, health.nausea, health.symptoms.pain]
                .map { $0 ?? 0 }
                .reduce(0, +)
            let expected: [Exposure: Bool?] = [
                .lateBedtime: health.sleep.bedtimeFromUsual.map { 2 * $0 >= 3 },
                .lateWaking: health.sleep.wakeTimeFromUsual.map { 2 * $0 >= 3 },
                .lessDeepSleep: pair(deep, usualDeep).map { 10 * $0.0 <= 7 * $0.1 },
                .moreBreathingDisturbances: health.sleep.breathingDisturbances?.fromUsual.map { $0 >= 5 },
                .extraSodium: health.diet.sodium?.fromUsual.map { $0 >= 1_000 },
                .extraSugar: health.diet.sugar?.fromUsual.map { $0 >= 50 },
                .longTimeWithoutFood: pair(clock, health.diet.hoursSinceFood).flatMap { (10 ... 21).contains($0.0) ? $0.1 >= 6 : nil },
                .lessWater: pair(health.water, health.baselines.water).map { 2 * $0.0 <= $0.1 },
                .raisedBloodPressure: health.vitals.systolicBloodPressure?.fromUsual.map { $0 >= 10 },
                .lowBloodGlucose: health.vitals.bloodGlucose.map { $0 < 70 },
                .highHeartRateNotification: health.vitals.highestHeartRate.map { _ in health.vitals.highHeartRateEvents != nil },
                .loudHeadphones: health.mind.headphoneAudioExposure.map { $0 >= 80 },
                .highUVIndex: health.uvIndex.map { $0 >= 6 },
                .positiveOvulationTest: health.cycle.ovulationTestPositive,
                .prodromeSymptoms: keepsTrack ? prodrome > 0 : nil
            ]
            let features = TrainingExample.Features(
                weather: TrainingExample.SeriesFeatures(
                    level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                ),
                barometer: nil,
                time: time,
                health: health
            )

            let actual = Dictionary(uniqueKeysWithValues: expected.keys.map { ($0, $0.isPresent(in: features)) })

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // Each event's own value is drawn from every value it can take, on both sides of its threshold,
    // everything else fixed: a count that reads as none when missing includes it; a measurement's or
    // an amount's doesn't, as a missing one isn't a value. Whether the event has an answer must be
    // the same for each, or the matched sets and the ordinary days would keep the hours with the
    // event that the others lose.
    @Test("Whether an event of Health's detail has an answer never turns on whether it holds", .tags(.randomized))
    func whetherAnEventHasAnAnswerNeverTurnsOnWhetherItHolds() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func draw(_ range: ClosedRange<Int>) -> Double? {
                generator.bernoulli(0.25) ? nil : Double(generator.integer(in: range))
            }
            let usualDeep = draw(1 ... 12)
            let usuals = (
                breathing: draw(0 ... 15), sodium: draw(0 ... 4_000), sugar: draw(0 ... 150), water: draw(1 ... 3_000), pressure: draw(100 ... 150)
            )
            let clock = draw(0 ... 23)
            let keepsTrack = generator.bernoulli(0.5)
            let measured = draw(60 ... 180)
            let time = clock.map { clock in
                let angle = 2 * Double.pi * clock / 24
                return TrainingExample.TimeFeatures(
                    hourSine: sin(angle), hourCosine: cos(angle), weekdaySine: 0, weekdayCosine: 1, isWeekend: false, isHoliday: nil
                )
            }
            func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
                TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    time: time,
                    health: health
                )
            }
            func against(_ value: Double, _ usual: Double?) -> TrainingExample.HealthValueFeatures {
                TrainingExample.HealthValueFeatures(value: value, fromUsual: usual.map { value - $0 })
            }
            func sleep(_ sleep: TrainingExample.HealthSleepFeatures) -> TrainingExample.Features {
                features(TrainingExample.HealthFeatures(sleep: sleep))
            }
            func diet(_ diet: TrainingExample.HealthDietFeatures) -> TrainingExample.Features {
                features(TrainingExample.HealthFeatures(diet: diet))
            }
            func vitals(_ vitals: TrainingExample.HealthVitalFeatures) -> TrainingExample.Features {
                features(TrainingExample.HealthFeatures(vitals: vitals))
            }
            let tracked = TrainingExample.HealthSymptomFeatures(keepsTrack: keepsTrack)
            let values: [Exposure: [TrainingExample.Features]] = [
                .lateBedtime: [-2, 0, 1.5, 3].map { sleep(TrainingExample.HealthSleepFeatures(bedtimeFromUsual: $0)) },
                .lateWaking: [-2, 0, 1.5, 3].map { sleep(TrainingExample.HealthSleepFeatures(wakeTimeFromUsual: $0)) },
                .lessDeepSleep: [0, 1, 4, 12].map { deep in
                    sleep(TrainingExample.HealthSleepFeatures(deepSleepFromUsual: usualDeep.map { deep - $0 }, usualDeepSleepHours: usualDeep))
                },
                .moreBreathingDisturbances: [0, 5, 10, 25].map {
                    sleep(TrainingExample.HealthSleepFeatures(breathingDisturbances: against($0, usuals.breathing)))
                },
                .extraSodium: [0, 2_000, 4_000, 6_000].map { diet(TrainingExample.HealthDietFeatures(sodium: against($0, usuals.sodium))) },
                .extraSugar: [0, 50, 150, 250].map { diet(TrainingExample.HealthDietFeatures(sugar: against($0, usuals.sugar))) },
                .longTimeWithoutFood: [0, 3, 6, 12].map { diet(TrainingExample.HealthDietFeatures(hoursSinceFood: $0)) },
                .lessWater: [0, 500, 1_500, 4_000].map {
                    features(TrainingExample.HealthFeatures(water: $0, baselines: TrainingExample.HealthBaselines(water: usuals.water)))
                },
                .raisedBloodPressure: [90, 120, 140, 180].map {
                    vitals(TrainingExample.HealthVitalFeatures(systolicBloodPressure: against($0, usuals.pressure)))
                },
                .lowBloodGlucose: [40, 69, 70, 140].map { vitals(TrainingExample.HealthVitalFeatures(bloodGlucose: $0)) },
                .highHeartRateNotification: [nil, 1, 3].map {
                    vitals(TrainingExample.HealthVitalFeatures(highestHeartRate: measured, highHeartRateEvents: $0))
                },
                .loudHeadphones: [50, 79, 80, 100].map {
                    features(TrainingExample.HealthFeatures(mind: TrainingExample.HealthMindFeatures(headphoneAudioExposure: $0)))
                },
                .highUVIndex: [0, 5, 6, 11].map { features(TrainingExample.HealthFeatures(uvIndex: $0)) },
                .positiveOvulationTest: [false, true].map {
                    features(TrainingExample.HealthFeatures(cycle: TrainingExample.HealthCycleFeatures(ovulationTestPositive: $0)))
                },
                .prodromeSymptoms: [nil, 1, 3].map { features(TrainingExample.HealthFeatures(fatigue: $0, symptoms: tracked)) }
            ]
            let expected = Set(values.keys)

            let actual = Set(values.filter { exposure, features in Set(features.map { exposure.isPresent(in: $0) == nil }).count == 1 }.keys)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}

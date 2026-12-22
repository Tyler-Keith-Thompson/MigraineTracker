import Foundation
import Testing
import TrainingSetModule
@testable import InsightsModule

// Each event read from Health's detail at its threshold, a little short of it, and without the
// values it reads. A measurement against the person's usual has no answer when either is missing;
// an amount logged by hand has none on a day without a log; a notification has none on a day the
// heart wasn't measured; the prodrome has none until the person keeps track of their symptoms.
@Suite("InsightsModule: Health detail exposures")
struct HealthDetailExposureTests {
    // 1.5 hours after the usual bedtime, so 1.49 is on time enough; an early night is not late.
    @Test func aLateBedtimeIsAnHourAndAHalfOrMorePastTheUsual() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [Double?] = [1.5, 3, 1.49, -2, nil]
        let expected: [Bool?] = [true, true, false, false, nil]

        let actual = values.map { hours in
            Exposure.lateBedtime.isPresent(
                in: features(TrainingExample.HealthFeatures(sleep: TrainingExample.HealthSleepFeatures(bedtimeFromUsual: hours)))
            )
        }

        #expect(actual == expected)
    }

    @Test func lateWakingIsAnHourAndAHalfOrMorePastTheUsualWakeTime() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [Double?] = [1.5, 1.49, -1.5, nil]
        let expected: [Bool?] = [true, false, false, nil]

        let actual = values.map { hours in
            Exposure.lateWaking.isPresent(
                in: features(TrainingExample.HealthFeatures(sleep: TrainingExample.HealthSleepFeatures(wakeTimeFromUsual: hours)))
            )
        }

        #expect(actual == expected)
    }

    // A usual of 2 hours: 30% under it is 1.4 hours, so 1.375 is less deep sleep and 1.5 is not.
    // Without the night's stages or the usual, no answer. The night is the one the hour's day's noon
    // reads, which the hour's own main sleep (deepSleepHours) needn't be: only that one counts.
    @Test func lessDeepSleepIsThirtyPercentOrMoreUnderTheUsual() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        func health(deep: Double?, usual: Double?) -> TrainingExample.HealthFeatures {
            let fromUsual = deep.flatMap { deep in usual.map { deep - $0 } }
            return TrainingExample.HealthFeatures(
                sleep: TrainingExample.HealthSleepFeatures(deepSleepHours: 5, deepSleepFromUsual: fromUsual, usualDeepSleepHours: usual)
            )
        }
        // Exactly the share of the usual 30% under it leaves counts.
        let atTheThreshold = 2 * (1 - 30.0 / 100)
        let cases = [health(deep: 1.375, usual: 2), health(deep: atTheThreshold, usual: 2), health(deep: 0, usual: 2), health(deep: 1.5, usual: 2),
                     health(deep: 3, usual: 2), health(deep: 1, usual: nil), health(deep: nil, usual: 2)]
        let expected: [Bool?] = [true, true, true, false, false, nil, nil]

        let actual = cases.map { Exposure.lessDeepSleep.isPresent(in: features($0)) }

        #expect(actual == expected)
    }

    @Test func moreBreathingDisturbancesAreFiveAnHourOrMoreAboveTheUsual() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [TrainingExample.HealthValueFeatures?] = [
            TrainingExample.HealthValueFeatures(value: 8, fromUsual: 5),
            TrainingExample.HealthValueFeatures(value: 7.9, fromUsual: 4.9),
            TrainingExample.HealthValueFeatures(value: 20, fromUsual: nil),
            nil
        ]
        let expected: [Bool?] = [true, false, nil, nil]

        let actual = values.map { breathing in
            Exposure.moreBreathingDisturbances.isPresent(
                in: features(TrainingExample.HealthFeatures(sleep: TrainingExample.HealthSleepFeatures(breathingDisturbances: breathing)))
            )
        }

        #expect(actual == expected)
    }

    // Against the usual alone: a day with no sodium logged, or none usual yet, has no answer.
    @Test func extraSodiumIsAThousandMilligramsOrMoreAboveTheUsual() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [TrainingExample.HealthValueFeatures?] = [
            TrainingExample.HealthValueFeatures(value: 3_300, fromUsual: 1_000),
            TrainingExample.HealthValueFeatures(value: 3_299, fromUsual: 999),
            TrainingExample.HealthValueFeatures(value: 9_000, fromUsual: nil),
            nil
        ]
        let expected: [Bool?] = [true, false, nil, nil]

        let actual = values.map { sodium in
            Exposure.extraSodium.isPresent(in: features(TrainingExample.HealthFeatures(diet: TrainingExample.HealthDietFeatures(sodium: sodium))))
        }

        #expect(actual == expected)
    }

    @Test func extraSugarIsFiftyGramsOrMoreAboveTheUsual() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [TrainingExample.HealthValueFeatures?] = [
            TrainingExample.HealthValueFeatures(value: 100, fromUsual: 50),
            TrainingExample.HealthValueFeatures(value: 99, fromUsual: 49),
            TrainingExample.HealthValueFeatures(value: 300, fromUsual: nil),
            nil
        ]
        let expected: [Bool?] = [true, false, nil, nil]

        let actual = values.map { sugar in
            Exposure.extraSugar.isPresent(in: features(TrainingExample.HealthFeatures(diet: TrainingExample.HealthDietFeatures(sugar: sugar))))
        }

        #expect(actual == expected)
    }

    // At 10:00 through 21:59 on the person's clock: 6 hours since food is a long gap, 5 not. At
    // 09:00 and 22:00, after the night's fast, no answer; nor without food logged in the day, or
    // without the hour's place in the day. The clock is read to the nearest minute, so a hair before
    // 10:00 is 10:00 and a hair before 22:00 is 22:00.
    @Test func aLongTimeWithoutFoodIsSixHoursOrMoreFromTenToTwentyTwo() {
        func features(clock: Double?, hoursSinceFood: Double?) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            let time = clock.map { clock in
                let angle = 2 * Double.pi * clock / 24
                return TrainingExample.TimeFeatures(
                    hourSine: sin(angle), hourCosine: cos(angle), weekdaySine: 0, weekdayCosine: 1, isWeekend: false, isHoliday: nil
                )
            }
            return TrainingExample.Features(
                weather: weather,
                barometer: nil,
                time: time,
                health: TrainingExample.HealthFeatures(diet: TrainingExample.HealthDietFeatures(hoursSinceFood: hoursSinceFood))
            )
        }
        let cases = [
            features(clock: 10, hoursSinceFood: 6), features(clock: 21.5, hoursSinceFood: 7), features(clock: 15, hoursSinceFood: 5),
            features(clock: 9, hoursSinceFood: 12), features(clock: 22, hoursSinceFood: 6), features(clock: 0, hoursSinceFood: 6),
            features(clock: 12, hoursSinceFood: nil), features(clock: nil, hoursSinceFood: 8),
            features(clock: 10 - 1e-6, hoursSinceFood: 6), features(clock: 22 - 1e-6, hoursSinceFood: 6)
        ]
        let expected: [Bool?] = [true, true, false, nil, nil, nil, nil, nil, true, nil]

        let actual = cases.map { Exposure.longTimeWithoutFood.isPresent(in: $0) }

        #expect(actual == expected)
    }

    // Half a usual 2,000 ml is 1,000. Without a water log kept (no water) there is no answer, as a
    // day says nothing; with one, a day without any reads 0, which is less.
    @Test func lessWaterIsHalfTheUsualOrLess() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        func health(_ water: Double?, usual: Double?) -> TrainingExample.HealthFeatures {
            TrainingExample.HealthFeatures(water: water, baselines: TrainingExample.HealthBaselines(water: usual))
        }
        let cases = [
            health(1_000, usual: 2_000), health(1_001, usual: 2_000), health(nil, usual: 2_000), health(100, usual: nil), health(0, usual: 2_000)
        ]
        let expected: [Bool?] = [true, false, nil, nil, true]

        let actual = cases.map { Exposure.lessWater.isPresent(in: features($0)) }

        #expect(actual == expected)
    }

    @Test func raisedBloodPressureIsTenMillimetersOrMoreAboveTheUsualSystolic() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [TrainingExample.HealthValueFeatures?] = [
            TrainingExample.HealthValueFeatures(value: 130, fromUsual: 10),
            TrainingExample.HealthValueFeatures(value: 129, fromUsual: 9),
            TrainingExample.HealthValueFeatures(value: 180, fromUsual: nil),
            nil
        ]
        let expected: [Bool?] = [true, false, nil, nil]

        let actual = values.map { pressure in
            Exposure.raisedBloodPressure.isPresent(
                in: features(TrainingExample.HealthFeatures(vitals: TrainingExample.HealthVitalFeatures(systolicBloodPressure: pressure)))
            )
        }

        #expect(actual == expected)
    }

    // Under 70 mg/dL, so 70 itself isn't low.
    @Test func lowBloodGlucoseIsUnderSeventy() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [Double?] = [69.9, 70, 120, nil]
        let expected: [Bool?] = [true, false, false, nil]

        let actual = values.map { glucose in
            Exposure.lowBloodGlucose.isPresent(
                in: features(TrainingExample.HealthFeatures(vitals: TrainingExample.HealthVitalFeatures(bloodGlucose: glucose)))
            )
        }

        #expect(actual == expected)
    }

    // Answered on a day the heart was measured, its highest rate known, whatever the notifications;
    // a notification on a day without it has no answer either, so whether a day answers never turns
    // on the notification.
    @Test func aHighHeartRateNotificationAnswersOnADayTheHeartWasMeasured() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let cases = [
            TrainingExample.HealthVitalFeatures(highestHeartRate: 140, highHeartRateEvents: 1),
            TrainingExample.HealthVitalFeatures(highestHeartRate: 140, highHeartRateEvents: 3),
            TrainingExample.HealthVitalFeatures(highestHeartRate: 90, highHeartRateEvents: nil),
            TrainingExample.HealthVitalFeatures(highestHeartRate: nil, highHeartRateEvents: 1)
        ]
        let expected: [Bool?] = [true, true, false, nil]

        let actual = cases.map { Exposure.highHeartRateNotification.isPresent(in: features(TrainingExample.HealthFeatures(vitals: $0))) }

        #expect(actual == expected)
    }

    @Test func loudHeadphonesAverageEightyDecibelsOrMore() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [Double?] = [80, 79.9, nil]
        let expected: [Bool?] = [true, false, nil]

        let actual = values.map { sound in
            Exposure.loudHeadphones.isPresent(
                in: features(TrainingExample.HealthFeatures(mind: TrainingExample.HealthMindFeatures(headphoneAudioExposure: sound)))
            )
        }

        #expect(actual == expected)
    }

    @Test func aHighUVIndexIsSixOrMore() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [Double?] = [6, 5.9, 0, nil]
        let expected: [Bool?] = [true, false, false, nil]

        let actual = values.map { Exposure.highUVIndex.isPresent(in: features(TrainingExample.HealthFeatures(uvIndex: $0))) }

        #expect(actual == expected)
    }

    @Test func aPositiveOvulationTestIsTheCyclesTest() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [Bool?] = [true, false, nil]

        let actual = values.map { positive in
            Exposure.positiveOvulationTest.isPresent(
                in: features(TrainingExample.HealthFeatures(cycle: TrainingExample.HealthCycleFeatures(ovulationTestPositive: positive)))
            )
        }

        #expect(actual == values)
    }

    // Any of fatigue, a change in mood or appetite, nausea or an ache, once the person keeps track;
    // dizziness and the other groups aren't the prodrome's. Before they keep track, no answer, even
    // with a symptom noted, so whether a day answers never turns on its symptoms.
    @Test func theProdromeIsFatigueMoodAppetiteNauseaOrAchesOnceThePersonKeepsTrack() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let tracked = TrainingExample.HealthSymptomFeatures(keepsTrack: true)
        let cases = [
            TrainingExample.HealthFeatures(fatigue: 1, symptoms: tracked),
            TrainingExample.HealthFeatures(moodChanges: 1, symptoms: tracked),
            TrainingExample.HealthFeatures(appetiteChanges: 2, symptoms: tracked),
            TrainingExample.HealthFeatures(nausea: 1, symptoms: tracked),
            TrainingExample.HealthFeatures(symptoms: TrainingExample.HealthSymptomFeatures(pain: 1, keepsTrack: true)),
            TrainingExample.HealthFeatures(dizziness: 1, symptoms: TrainingExample.HealthSymptomFeatures(respiratory: 2, keepsTrack: true)),
            TrainingExample.HealthFeatures(symptoms: tracked),
            TrainingExample.HealthFeatures(fatigue: 1, symptoms: TrainingExample.HealthSymptomFeatures(pain: 1))
        ]
        let expected: [Bool?] = [true, true, true, true, true, false, false, nil]

        let actual = cases.map { Exposure.prodromeSymptoms.isPresent(in: features($0)) }

        #expect(actual == expected)
    }
}

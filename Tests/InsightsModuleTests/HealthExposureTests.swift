import Testing
import TrainingSetModule
@testable import InsightsModule

// Each Health event at its threshold, a little short of it, and without the values it reads. A
// measurement is compared with the person's usual value (HealthBaselines), so it has no answer when
// either is missing; a drink or a cup of coffee is logged by hand, so a day without a log reads as
// none once the person has a usual value, and has no answer before.
@Suite("InsightsModule: Health exposures")
struct HealthExposureTests {
    @Test func everyHealthEventReadsHealthWithItsThreshold() {
        let expected: [Exposure: Double?] = [
            .shortSleep: 6,
            .lowHeartRateVariability: 20,
            .highRestingHeartRate: 5,
            .raisedWristTemperature: 0.5,
            .alcoholicDrinks: 3,
            .extraCaffeine: 200,
            .fewerSteps: 50,
            .menstrualFlow: nil
        ]

        let actual = Dictionary(uniqueKeysWithValues: Exposure.allCases.filter { $0.source == .health }.map { ($0, $0.threshold) })

        #expect(actual == expected)
    }

    @Test func theHealthEventsComeAfterEveryOtherSoTheirOrderStays() {
        let expectedFirst: Exposure = .shortSleep
        let expectedCount = 8

        let actual = Array(Exposure.allCases.drop { $0.source != .health })

        #expect(actual.first == expectedFirst)
        #expect(actual.count == expectedCount)
        #expect(actual.allSatisfy { $0.source == .health })
    }

    // Under 6 hours, so 6 itself is a night long enough.
    @Test func shortSleepIsUnderSixHours() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [Double?] = [5.99, 6, 8, nil]
        let expected: [Bool?] = [true, false, false, nil]

        let actual = values.map { hours in
            Exposure.shortSleep.isPresent(in: features(TrainingExample.HealthFeatures(sleepHours: hours)))
        }

        #expect(actual == expected)
    }

    // 20% below a usual 50 ms is 40.
    @Test func lowHeartRateVariabilityIsTwentyPercentOrMoreBelowTheUsual() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        func health(_ level: Double?, usual: Double?) -> TrainingExample.HealthFeatures {
            TrainingExample.HealthFeatures(
                heartRateVariability: level.map { TrainingExample.HealthLevelFeatures(level: $0, twentyFourHourChange: nil) },
                baselines: TrainingExample.HealthBaselines(heartRateVariability: usual)
            )
        }
        let cases = [
            health(40, usual: 50), health(30, usual: 50), health(40.01, usual: 50),
            health(60, usual: 50), health(nil, usual: 50), health(30, usual: nil)
        ]
        let expected: [Bool?] = [true, true, false, false, nil, nil]

        let actual = cases.map { Exposure.lowHeartRateVariability.isPresent(in: features($0)) }

        #expect(actual == expected)
    }

    @Test func highRestingHeartRateIsFiveBeatsOrMoreAboveTheUsual() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        func health(_ level: Double?, usual: Double?) -> TrainingExample.HealthFeatures {
            TrainingExample.HealthFeatures(
                restingHeartRate: level.map { TrainingExample.HealthLevelFeatures(level: $0, twentyFourHourChange: nil) },
                baselines: TrainingExample.HealthBaselines(restingHeartRate: usual)
            )
        }
        let cases = [health(65, usual: 60), health(64.99, usual: 60), health(55, usual: 60), health(nil, usual: 60), health(70, usual: nil)]
        let expected: [Bool?] = [true, false, false, nil, nil]

        let actual = cases.map { Exposure.highRestingHeartRate.isPresent(in: features($0)) }

        #expect(actual == expected)
    }

    @Test func raisedWristTemperatureIsHalfADegreeOrMoreAboveTheUsual() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        func health(_ level: Double?, usual: Double?) -> TrainingExample.HealthFeatures {
            TrainingExample.HealthFeatures(
                wristTemperature: level.map { TrainingExample.HealthLevelFeatures(level: $0, twentyFourHourChange: nil) },
                baselines: TrainingExample.HealthBaselines(wristTemperature: usual)
            )
        }
        let cases = [health(34.5, usual: 34), health(34.49, usual: 34), health(33.5, usual: 34), health(nil, usual: 34), health(35, usual: nil)]
        let expected: [Bool?] = [true, false, false, nil, nil]

        let actual = cases.map { Exposure.raisedWristTemperature.isPresent(in: features($0)) }

        #expect(actual == expected)
    }

    // A day without a log reads as none once the person logs drinks (a usual value), and has no
    // answer before; nor has a day with one, so whether an hour answers never turns on the drinks.
    @Test func alcoholicDrinksAreThreeOrMoreAnsweredOnlyOnceThereIsAUsualValue() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        func health(_ drinks: Double?, usual: Double?) -> TrainingExample.HealthFeatures {
            TrainingExample.HealthFeatures(alcoholicBeverages: drinks, baselines: TrainingExample.HealthBaselines(alcoholicBeverages: usual))
        }
        let cases = [health(3, usual: 0), health(2.9, usual: 0), health(nil, usual: 0), health(4, usual: nil), health(nil, usual: nil)]
        let expected: [Bool?] = [true, false, false, nil, nil]

        let actual = cases.map { Exposure.alcoholicDrinks.isPresent(in: features($0)) }

        #expect(actual == expected)
    }

    // Against the usual alone: 200 mg over a usual 100 is 300; with no usual value, none.
    @Test func extraCaffeineIsTwoHundredMilligramsOrMoreAboveTheUsual() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        func health(_ caffeine: Double?, usual: Double?) -> TrainingExample.HealthFeatures {
            TrainingExample.HealthFeatures(caffeine: caffeine, baselines: TrainingExample.HealthBaselines(caffeine: usual))
        }
        let cases = [health(300, usual: 100), health(299.9, usual: 100), health(nil, usual: 100), health(nil, usual: 0), health(500, usual: nil)]
        let expected: [Bool?] = [true, false, false, false, nil]

        let actual = cases.map { Exposure.extraCaffeine.isPresent(in: features($0)) }

        #expect(actual == expected)
    }

    // Half a usual 8,000 is 4,000.
    @Test func fewerStepsAreHalfTheUsualOrFewer() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        func health(_ steps: Double?, usual: Double?) -> TrainingExample.HealthFeatures {
            TrainingExample.HealthFeatures(steps: steps, baselines: TrainingExample.HealthBaselines(steps: usual))
        }
        let cases = [health(4_000, usual: 8_000), health(4_001, usual: 8_000), health(nil, usual: 8_000), health(1_000, usual: nil)]
        let expected: [Bool?] = [true, false, nil, nil]

        let actual = cases.map { Exposure.fewerSteps.isPresent(in: features($0)) }

        #expect(actual == expected)
    }

    @Test func aFlowDayIsTheDaysFlowRecord() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let values: [Bool?] = [true, false, nil]

        let actual = values.map { Exposure.menstrualFlow.isPresent(in: features(TrainingExample.HealthFeatures(menstrualFlowToday: $0))) }

        #expect(actual == values)
    }

    // Every Health value given and none of the weather's changes: only the Health events answer.
    @Test func noOtherEventReadsHealth() {
        func features(_ health: TrainingExample.HealthFeatures) -> TrainingExample.Features {
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
            )
            return TrainingExample.Features(weather: weather, barometer: nil, health: health)
        }
        let health = TrainingExample.HealthFeatures(
            sleepHours: 4,
            heartRateVariability: TrainingExample.HealthLevelFeatures(level: 10, twentyFourHourChange: -20),
            restingHeartRate: TrainingExample.HealthLevelFeatures(level: 90, twentyFourHourChange: 20),
            wristTemperature: TrainingExample.HealthLevelFeatures(level: 37, twentyFourHourChange: 2),
            steps: 10,
            caffeine: 900,
            alcoholicBeverages: 9,
            menstrualFlowToday: true,
            baselines: TrainingExample.HealthBaselines(
                heartRateVariability: 50, restingHeartRate: 60, wristTemperature: 34, steps: 8_000, caffeine: 100, alcoholicBeverages: 0
            )
        )
        let expected = Exposure.allCases.filter { $0.source == .health }

        let actual = Exposure.allCases.filter { $0.isPresent(in: features(health)) != nil }

        #expect(actual == expected)
    }

    // Four weeks from a flow day is about the next cycle's flow day, so the flow compares weeks 1 to
    // 3 alone; every other event all four.
    @Test func theFlowComparesOnlyTheFirstThreeWeeksEitherSide() {
        let expected: [Exposure: [Int]] = Dictionary(
            uniqueKeysWithValues: Exposure.allCases.map { ($0, $0 == .menstrualFlow ? [1, 2, 3] : [1, 2, 3, 4]) }
        )

        let actual = Dictionary(uniqueKeysWithValues: Exposure.allCases.map { ($0, $0.controlWeeks) })

        #expect(actual == expected)
    }
}

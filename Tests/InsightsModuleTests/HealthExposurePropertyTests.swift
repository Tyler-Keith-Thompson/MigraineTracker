// Property tests: any Health values give each Health event the answer a naive reference does. Each
// test is self-contained; see HealthExposureTests.swift for hand-worked cases.

import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: Health exposure properties", .timeLimit(.minutes(1)))
struct HealthExposurePropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Each value is missing a quarter of the time, else a whole number
    // near the thresholds. The reference writes each rule out on its own: a measurement against its
    // usual value as a percentage or a difference, a logged amount with a missing day as none once a
    // usual value exists and no answer without one.
    @Test("Any Health values give the answers the naive reference does", .tags(.randomized))
    func anyValuesMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func draw(_ range: ClosedRange<Int>) -> Double? {
                generator.bernoulli(0.25) ? nil : Double(generator.integer(in: range))
            }
            func level(_ range: ClosedRange<Int>) -> TrainingExample.HealthLevelFeatures? {
                draw(range).map { TrainingExample.HealthLevelFeatures(level: $0, twentyFourHourChange: nil) }
            }
            let flow: Bool? = generator.bernoulli(0.25) ? nil : generator.bernoulli(0.5)
            let health = TrainingExample.HealthFeatures(
                sleepHours: draw(3 ... 9),
                heartRateVariability: level(20 ... 80),
                restingHeartRate: level(50 ... 80),
                wristTemperature: level(33 ... 37),
                steps: draw(0 ... 12_000),
                caffeine: draw(0 ... 600),
                alcoholicBeverages: draw(0 ... 6),
                menstrualFlowToday: flow,
                baselines: TrainingExample.HealthBaselines(
                    heartRateVariability: draw(20 ... 80),
                    restingHeartRate: draw(50 ... 80),
                    wristTemperature: draw(33 ... 37),
                    steps: draw(0 ... 12_000),
                    caffeine: draw(0 ... 400),
                    alcoholicBeverages: draw(0 ... 2)
                )
            )
            let usual = health.baselines
            func pair(_ value: Double?, _ usual: Double?) -> (Double, Double)? {
                guard let value, let usual else { return nil }
                return (value, usual)
            }
            let expected: [Exposure: Bool?] = [
                .shortSleep: health.sleepHours.map { $0 < 6 },
                .lowHeartRateVariability: pair(health.heartRateVariability?.level, usual.heartRateVariability).map { $0.0 <= 0.8 * $0.1 },
                .highRestingHeartRate: pair(health.restingHeartRate?.level, usual.restingHeartRate).map { $0.0 - $0.1 >= 5 },
                .raisedWristTemperature: pair(health.wristTemperature?.level, usual.wristTemperature).map { $0.0 - $0.1 >= 0.5 },
                .alcoholicDrinks: usual.alcoholicBeverages.map { _ in (health.alcoholicBeverages ?? 0) - 3 >= 0 },
                .extraCaffeine: usual.caffeine.map { (health.caffeine ?? 0) - $0 >= 200 },
                .fewerSteps: pair(health.steps, usual.steps).map { 2 * $0.0 <= $0.1 },
                .menstrualFlow: flow
            ]
            let features = TrainingExample.Features(
                weather: TrainingExample.SeriesFeatures(
                    level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                ),
                barometer: nil,
                health: health
            )

            let actual = Dictionary(uniqueKeysWithValues: Exposure.allCases.filter { $0.source == .health }.map { ($0, $0.isPresent(in: features)) })

            #expect(actual == expected, "seed \(seed)")
        }
    }

    // Each event's own value is drawn from every value it can take, on both sides of its threshold,
    // everything else fixed: a logged amount's includes nothing logged, which is none; a
    // measurement's doesn't, as a missing one isn't a value. Whether the event has an answer must
    // be the same for each, or the matched sets and the ordinary days would keep the hours with the
    // event that the others lose.
    @Test("Whether a Health event has an answer never turns on whether it holds", .tags(.randomized))
    func whetherAnEventHasAnAnswerNeverTurnsOnWhetherItHolds() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func draw(_ range: ClosedRange<Int>) -> Double? {
                generator.bernoulli(0.25) ? nil : Double(generator.integer(in: range))
            }
            func level(_ value: Double?) -> TrainingExample.HealthLevelFeatures? {
                value.map { TrainingExample.HealthLevelFeatures(level: $0, twentyFourHourChange: nil) }
            }
            let baselines = TrainingExample.HealthBaselines(
                heartRateVariability: draw(20 ... 80),
                restingHeartRate: draw(50 ... 80),
                wristTemperature: draw(33 ... 37),
                steps: draw(0 ... 12_000),
                caffeine: draw(0 ... 400),
                alcoholicBeverages: draw(0 ... 2)
            )
            let fixed = TrainingExample.HealthFeatures(
                sleepHours: draw(3 ... 9),
                heartRateVariability: level(draw(20 ... 80)),
                restingHeartRate: level(draw(50 ... 80)),
                wristTemperature: level(draw(33 ... 37)),
                steps: draw(0 ... 12_000),
                caffeine: draw(0 ... 600),
                alcoholicBeverages: draw(0 ... 6),
                menstrualFlowToday: generator.bernoulli(0.25) ? nil : generator.bernoulli(0.5),
                baselines: baselines
            )
            func health(
                sleep: Double?? = .none,
                heartRateVariability: Double?? = .none,
                restingHeartRate: Double?? = .none,
                wristTemperature: Double?? = .none,
                steps: Double?? = .none,
                caffeine: Double?? = .none,
                drinks: Double?? = .none,
                flow: Bool?? = .none
            ) -> TrainingExample.Features {
                let health = TrainingExample.HealthFeatures(
                    sleepHours: sleep ?? fixed.sleepHours,
                    heartRateVariability: heartRateVariability.map(level) ?? fixed.heartRateVariability,
                    restingHeartRate: restingHeartRate.map(level) ?? fixed.restingHeartRate,
                    wristTemperature: wristTemperature.map(level) ?? fixed.wristTemperature,
                    steps: steps ?? fixed.steps,
                    caffeine: caffeine ?? fixed.caffeine,
                    alcoholicBeverages: drinks ?? fixed.alcoholicBeverages,
                    menstrualFlowToday: flow ?? fixed.menstrualFlowToday,
                    baselines: fixed.baselines
                )
                return TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    health: health
                )
            }
            let values: [Exposure: [TrainingExample.Features]] = [
                .shortSleep: [3, 5.9, 6, 9].map { health(sleep: $0) },
                .lowHeartRateVariability: [10, 40, 60, 90].map { health(heartRateVariability: $0) },
                .highRestingHeartRate: [45, 60, 75, 90].map { health(restingHeartRate: $0) },
                .raisedWristTemperature: [32, 34, 36, 38].map { health(wristTemperature: $0) },
                .alcoholicDrinks: [nil, 0, 2, 3, 6].map { health(drinks: $0) },
                .extraCaffeine: [nil, 0, 200, 400, 800].map { health(caffeine: $0) },
                .fewerSteps: [0, 3_000, 6_000, 15_000].map { health(steps: $0) },
                .menstrualFlow: [false, true].map { health(flow: $0) }
            ]
            let expected = Set(values.keys)

            let actual = Set(values.filter { exposure, features in Set(features.map { exposure.isPresent(in: $0) == nil }).count == 1 }.keys)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}

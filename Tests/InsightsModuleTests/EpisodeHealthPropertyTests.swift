// Property tests: any Health values and any triggers noted give the figures a naive reference does.
// Each test is self-contained; see EpisodeHealthTests.swift for hand-worked cases.

import Foundation
import Generators
import MigraineLog
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: the Health figures before an episode, properties", .timeLimit(.minutes(1)))
struct EpisodeHealthPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Each value is missing a third of the time, each trigger noted
    // half the time. The reference writes out each figure on its own, in the card's order.
    @Test("Any Health values and triggers give the figures the naive reference does", .tags(.randomized))
    func anyValuesMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 300, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            func draw(_ range: ClosedRange<Int>) -> Double? {
                generator.bernoulli(1.0 / 3) ? nil : Double(generator.integer(in: range)) / 4
            }
            func level(_ range: ClosedRange<Int>) -> TrainingExample.HealthLevelFeatures? {
                draw(range).map { TrainingExample.HealthLevelFeatures(level: $0, twentyFourHourChange: nil) }
            }
            let triggers = Set(Trigger.allCases.filter { _ in generator.bernoulli(0.5) })
            let health = TrainingExample.HealthFeatures(
                sleepHours: draw(8 ... 40),
                heartRateVariability: level(40 ... 400),
                restingHeartRate: level(160 ... 360),
                baselines: TrainingExample.HealthBaselines(heartRateVariability: draw(40 ... 400), restingHeartRate: draw(160 ... 360)),
                sleep: TrainingExample.HealthSleepFeatures(
                    deepSleepHours: draw(0 ... 12),
                    deepSleepFromUsual: draw(-4 ... 4),
                    usualDeepSleepHours: draw(0 ... 12),
                    awakeHours: draw(0 ... 8),
                    bedtimeFromUsual: draw(-12 ... 12),
                    wakeTimeFromUsual: draw(-12 ... 12)
                )
            )
            let stress = triggers.contains(.stress)
            let poorSleep = triggers.contains(.poorSleep)
            var expected: [HealthFigure] = []
            if stress, let value = health.heartRateVariability?.level {
                expected.append(HealthFigure(measure: .heartRateVariability, value: value, usual: health.baselines.heartRateVariability))
            }
            if stress, let value = health.restingHeartRate?.level {
                expected.append(HealthFigure(measure: .restingHeartRate, value: value, usual: health.baselines.restingHeartRate))
            }
            if stress || poorSleep, let value = health.sleepHours {
                expected.append(HealthFigure(measure: .sleep, value: value, usual: nil))
            }
            if poorSleep {
                if let usual = health.sleep.usualDeepSleepHours, let fromUsual = health.sleep.deepSleepFromUsual {
                    expected.append(HealthFigure(measure: .deepSleep, value: usual + fromUsual, usual: usual))
                } else if let value = health.sleep.deepSleepHours {
                    expected.append(HealthFigure(measure: .deepSleep, value: value, usual: nil))
                }
                if let value = health.sleep.awakeHours {
                    expected.append(HealthFigure(measure: .awake, value: value, usual: nil))
                }
                if let value = health.sleep.bedtimeFromUsual {
                    expected.append(HealthFigure(measure: .bedtime, value: value, usual: nil))
                }
                if let value = health.sleep.wakeTimeFromUsual {
                    expected.append(HealthFigure(measure: .wakeTime, value: value, usual: nil))
                }
            }
            let expectedNoted = [Trigger.poorSleep, .stress].filter(triggers.contains)

            let actual = EpisodeHealth(noted: triggers, health: health)

            #expect(actual?.figures ?? [] == expected, "seed \(seed)")
            #expect(actual.map(\.noted) == (expected.isEmpty ? nil : expectedNoted), "seed \(seed)")
        }
    }
}

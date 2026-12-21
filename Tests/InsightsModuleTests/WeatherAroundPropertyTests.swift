// Property tests: any history gives the low after an hour, and the largest change around it and
// its same-hour rate, that a naive reference works out. Each test is self-contained; see
// WeatherAroundTests.swift for hand-worked cases.

import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: the weather around the latest episodes, properties", .timeLimit(.minutes(1)))
struct WeatherAroundPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Up to 40 days of hours, each with the weather or not, its
    // pressure a whole hectopascal from 990 to 1,030 and its 12-hour change from −6 to 6 in halves;
    // an episode at any minute of them, in GMT. The reference reads the levels as a list: the low is
    // the first lowest from the episode's hour through the 24 after that the history reaches, risen
    // from when a level after it is higher; the week is every level within 84 hours of it; the percentile is the level at the nearest rank of
    // a tenth in the sorted list, with 168 or more; the card's change is the first largest of the
    // 12-hour changes at the episode's hour through 8 after; its rate counts the same hour of the 90
    // days before whose 9 hours are each a day or more from the start, by the lowest (for a fall) or
    // highest (for a rise) change of those 9 hours, and a change under 1 hPa has none.
    @Test("Any history gives the low and the change's rate the naive reference does", .tags(.randomized))
    func anyHistoryMatchesTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let origin = 499_000
            let hours = generator.integer(in: 1 ... 40 * 24)
            let density = generator.uniform(in: 0.3 ..< 1)
            var levels: [Int: Double] = [:]
            var changes: [Int: Double] = [:]
            for index in 0 ..< hours where generator.bernoulli(density) {
                levels[origin + index] = Double(generator.integer(in: 990 ... 1_030))
                changes[origin + index] = Double(generator.integer(in: -12 ... 12)) / 2
            }
            let episodeHour = origin + generator.integer(in: 0 ..< hours)
            levels[episodeHour] = levels[episodeHour] ?? 1_010
            changes[episodeHour] = changes[episodeHour] ?? -3
            let start = Date(timeIntervalSince1970: Double(episodeHour) * 3_600 + Double(generator.integer(in: 0 ... 59)) * 60)
            let examples = levels.keys.sorted().map { hour in
                TrainingExample(
                    hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                    features: TrainingExample.Features(
                        weather: TrainingExample.SeriesFeatures(
                            level: levels[hour] ?? 0, rateOfChange: nil, threeHourChange: nil,
                            sixHourChange: nil, twelveHourChange: changes[hour], twentyFourHourChange: nil
                        ),
                        barometer: nil
                    ),
                    label: false
                )
            }
            let latest = levels.keys.max() ?? episodeHour
            let known = min(24, latest - episodeHour)
            var expectedLow: LowAhead?
            if known > 0, let startLevel = levels[episodeHour] {
                let after = (1 ... known).compactMap { offset in levels[episodeHour + offset].map { (offset, $0) } }
                let lowest = after.map(\.1).min().map { Swift.min($0, startLevel) } ?? startLevel
                let hoursToLow = lowest < startLevel ? after.first { $0.1 == lowest }?.0 ?? 0 : 0
                let lowHour = episodeHour + hoursToLow
                let week = levels.filter { abs($0.key - lowHour) <= 84 }.values
                let sorted = levels.values.sorted()
                let percentile = sorted.count >= 168 ? sorted[Int((Double(sorted.count) / 10).rounded(.up)) - 1] : nil
                expectedLow = LowAhead(
                    startLevel: startLevel,
                    lowLevel: lowest,
                    hoursToLow: hoursToLow,
                    hoursKnown: known,
                    roseAfter: after.contains { $0.0 > hoursToLow && $0.1 > lowest },
                    isLowestOfWeek: week.allSatisfy { $0 >= lowest },
                    isBelowTenthPercentile: percentile.map { lowest <= $0 } ?? false
                )
            }
            var change = 0.0
            for offset in 0 ... 8 {
                if let candidate = changes[episodeHour + offset], abs(candidate) > abs(change) {
                    change = candidate
                }
            }
            let sameHours = (1 ... 90).map { episodeHour - 24 * $0 }
                .filter { day in (0 ... 8).allSatisfy { abs(Double(day + $0) * 3_600 - start.timeIntervalSince1970) >= 86_400 } }
                .compactMap { day -> Double? in
                    let window = (0 ... 8).compactMap { changes[day + $0] }
                    return change < 0 ? window.min() : window.max()
                }
            let asLarge = sameHours.filter { change < 0 ? $0 <= change : $0 >= change }.count
            let expectedRate = abs(change) < 1 || sameHours.count < 7 ? nil : BaseRate(ordinaryDays: sameHours.count, exposedOrdinaryDays: asLarge)
            let expectedChange = change
            let design = CaseCrossover(examples: examples, starts: [start], calendar: TrainingSet.gregorianInGMT)

            let actual = HourMatching(features: design.features, starts: [start], calendar: TrainingSet.gregorianInGMT).weather(at: start)

            #expect(actual?.low == expectedLow, "seed \(seed)")
            #expect(actual?.around.first { $0.quantity == .pressure }?.change == expectedChange, "seed \(seed)")
            #expect(actual?.around.first { $0.quantity == .pressure }?.rate == expectedRate, "seed \(seed)")
        }
    }
}

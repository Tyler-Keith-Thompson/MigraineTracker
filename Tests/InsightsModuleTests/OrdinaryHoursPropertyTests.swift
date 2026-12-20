// Property tests: any history and episodes give the pooled base rates a naive reference counts. Each
// test is self-contained; see EarlyLookTests.swift for hand-worked cases.

import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: ordinary hours properties", .timeLimit(.minutes(1)))
struct OrdinaryHoursPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Up to 150 days of hours, each with the weather or not, its fall
    // over a day drawn; up to six episodes at any minute of them, some close together, the first one
    // to three of them looked at together, in a calendar a whole number of hours from UTC. The
    // reference reads every example once, so an hour in two windows counts once: an ordinary hour is
    // one from 2,160 hours before a looked-at episode's whole hour up to it, a day or more from every
    // episode's start; its day is its time moved by the calendar's offset, in whole days since 1970;
    // a day the fall came before at one of its ordinary hours is exposed.
    @Test("Any history gives the pooled base rates the naive reference does", .tags(.randomized))
    func anyHistoryMatchesTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let origin = 1_767_607_200.0
            let hours = generator.integer(in: 0 ... 150 * 24)
            let density = generator.uniform(in: 0.1 ..< 1)
            var examples: [TrainingExample] = []
            for index in 0 ..< hours where generator.bernoulli(density) {
                let change = generator.bernoulli(0.03) ? -8.0 : -1
                examples.append(TrainingExample(
                    hour: Date(timeIntervalSince1970: origin + Double(index) * 3_600),
                    features: TrainingExample.Features(
                        weather: TrainingExample.SeriesFeatures(
                            level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil,
                            twentyFourHourChange: change
                        ),
                        barometer: nil
                    ),
                    label: false
                ))
            }
            let episodeCount = generator.integer(in: 1 ... 6)
            let span = Double(max(hours, 1)) * 3_600
            let starts = (0 ..< episodeCount).map { _ in Date(timeIntervalSince1970: origin + generator.uniform(in: 0 ..< span)) }
            let looked = Array(starts.prefix(generator.integer(in: 1 ... min(3, episodeCount))))
            let offset = generator.integer(in: -12 ... 14) * 3_600
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: offset) ?? .gmt
            let windows = looked.map { start in
                let episodeHour = (start.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600
                return (episodeHour - 2_160 * 3_600) ..< episodeHour
            }
            let ordinaryExamples = examples.filter { example in
                let time = example.hour.timeIntervalSince1970
                return windows.contains { $0.contains(time) } && starts.allSatisfy { abs($0.timeIntervalSince1970 - time) >= 86_400 }
            }
            let days = Dictionary(grouping: ordinaryExamples) { example in
                Int(((example.hour.timeIntervalSince1970 + Double(offset)) / 86_400).rounded(.down))
            }
            let exposed = days.values.filter { day in day.contains { ($0.features.weather.twentyFourHourChange ?? 0) <= -6 } }.count
            let expected = days.count >= 7 ? BaseRate(ordinaryDays: days.count, exposedOrdinaryDays: exposed) : nil
            let design = CaseCrossover(examples: examples, starts: starts, calendar: TrainingSet.gregorianInGMT)

            let actual = OrdinaryHours(features: design.features, starts: starts, calendar: calendar)
                .baseRates(before: looked)[.weatherPressureFellOverDay]

            #expect(actual == expected, "seed \(seed)")
        }
    }
}

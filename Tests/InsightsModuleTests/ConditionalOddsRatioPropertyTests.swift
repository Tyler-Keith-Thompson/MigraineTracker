// Property tests: any few matched sets give the p-value, the interval and the estimate a brute-force
// enumeration does, and any number up to a thousand keep the odds ratio's own rules. Each test is
// self-contained; see ConditionalOddsRatioTests.swift for hand-worked cases.

import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import InsightsModule

@Suite("InsightsModule: conditional odds ratio properties", .timeLimit(.minutes(1)))
struct ConditionalOddsRatioPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Up to 12 sets, each of 0 to 8 controls, each control exposed
    // one time in four and each episode at a rate drawn for the seed, from 0.5 to 0.95, so some
    // seeds give p-values far into the tail.
    // The reference enumerates every way the informative sets' episodes could have come out, each
    // with the chance the episode is one of its set's exposed members under an odds ratio ψ
    // (ψ·t / (ψ·t + n − t) for t of n members exposed), and sums the chances of the outcomes with at
    // least, or at most, as many exposed episodes as seen. The p-value is the first at ψ = 1; at the
    // interval's lower end the first is 2.5%, at its upper end the second; at the estimate the
    // episodes' chances add up to the count seen.
    @Test("Any few matched sets give the enumerated p-value, interval and estimate", .tags(.randomized))
    func anySetsMatchTheEnumeration() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let caseRate = generator.uniform(in: 0.5 ..< 0.95)
            let sets = (0 ..< generator.integer(in: 0 ... 12)).map { _ in
                let controls = generator.integer(in: 0 ... 8)
                let exposedControls = (0 ..< controls).filter { _ in generator.bernoulli(0.25) }.count
                return MatchedSet(caseExposed: generator.bernoulli(caseRate), controls: controls, exposedControls: exposedControls)
            }
            let informative = sets.filter { set in
                let exposed = set.exposedControls + (set.caseExposed ? 1 : 0)
                return exposed > 0 && exposed < set.controls + 1
            }
            let seen = informative.filter(\.caseExposed).count
            func chance(of set: MatchedSet, oddsRatio: Double) -> Double {
                let exposed = Double(set.exposedControls + (set.caseExposed ? 1 : 0))
                return oddsRatio * exposed / (oddsRatio * exposed + Double(set.controls + 1) - exposed)
            }
            func enumerated(oddsRatio: Double) -> (atLeast: Double, atMost: Double) {
                var atLeast = 0.0
                var atMost = 0.0
                for outcome in 0 ..< (1 << informative.count) {
                    var probability = 1.0
                    var exposed = 0
                    for (index, set) in informative.enumerated() {
                        let share = chance(of: set, oddsRatio: oddsRatio)
                        if outcome & (1 << index) != 0 {
                            probability *= share
                            exposed += 1
                        } else {
                            probability *= 1 - share
                        }
                    }
                    if exposed >= seen {
                        atLeast += probability
                    }
                    if exposed <= seen {
                        atMost += probability
                    }
                }
                return (atLeast, atMost)
            }
            let expectedPValue = informative.isEmpty ? 1 : enumerated(oddsRatio: 1).atLeast
            let tail = 0.025

            let actual: ConditionalOddsRatio
            do {
                actual = try ConditionalOddsRatio(sets: sets)
            } catch {
                Issue.record("A task never cancelled was cancelled, seed \(seed)")
                return
            }

            let pValueError = abs(actual.pValue - expectedPValue)
            #expect(pValueError < 1e-9, "seed \(seed)")
            #expect(pValueError <= 1e-9 * max(expectedPValue, 1e-300), "seed \(seed)")
            #expect(actual.lowerBound <= actual.estimate, "seed \(seed)")
            #expect(actual.estimate <= actual.upperBound, "seed \(seed)")
            if !informative.isEmpty, seen > 0 {
                #expect(abs(enumerated(oddsRatio: actual.lowerBound).atLeast - tail) < 1e-6, "seed \(seed)")
            }
            if !informative.isEmpty, seen < informative.count {
                #expect(abs(enumerated(oddsRatio: actual.upperBound).atMost - tail) < 1e-6, "seed \(seed)")
            }
            if seen > 0, seen < informative.count {
                let expectedCount = informative.reduce(0) { $0 + chance(of: $1, oddsRatio: actual.estimate) }
                #expect(abs(expectedCount - Double(seen)) < 1e-6, "seed \(seed)")
            }
        }
    }

    // A hundred to a thousand sets, as a year or more of daily episodes makes, with no reference to
    // compare with: the rules the odds ratio keeps whatever the sets. The exposure rates are drawn
    // for each seed, the episodes' from 0.05 to 0.6 and the controls' from 0.1 to 0.5, so some seeds
    // find the event before episodes more often and some less. The p-value is a probability, the
    // exact distribution's chances add up to 1 at ψ = 1 and at the estimate, both ends are finite
    // when the episodes were neither all exposed nor all unexposed, the interval holds the estimate,
    // and its lower end is above 1 exactly when the p-value is below 2.5%: the interval and the test
    // are one and the same.
    @Test("Any hundreds of matched sets keep the odds ratio's rules", .tags(.randomized))
    func manySetsKeepTheRules() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 30, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let caseRate = generator.uniform(in: 0.05 ..< 0.6)
            let controlRate = generator.uniform(in: 0.1 ..< 0.5)
            let sets = (0 ..< generator.integer(in: 100 ... 1_000)).map { _ in
                let controls = 2 * generator.integer(in: 0 ... 4)
                let exposedControls = (0 ..< controls).filter { _ in generator.bernoulli(controlRate) }.count
                return MatchedSet(caseExposed: generator.bernoulli(caseRate), controls: controls, exposedControls: exposedControls)
            }
            let informative = sets.filter(\.isInformative)
            let seen = informative.filter(\.caseExposed).count
            let distribution = PoissonBinomial(chances: informative.map { $0.caseExposureProbability(oddsRatio: 1) })

            let actual: ConditionalOddsRatio
            do {
                actual = try ConditionalOddsRatio(sets: sets)
            } catch {
                Issue.record("A task never cancelled was cancelled, seed \(seed)")
                return
            }

            #expect((0 ... 1).contains(actual.pValue), "seed \(seed)")
            #expect(abs(distribution.probabilities(logOddsRatio: 0).reduce(0, +) - 1) < 1e-9, "seed \(seed)")
            #expect(actual.lowerBound <= actual.estimate, "seed \(seed)")
            #expect(actual.estimate <= actual.upperBound, "seed \(seed)")
            #expect((actual.lowerBound > 1) == (actual.pValue < 0.025), "seed \(seed)")
            if seen > 0, seen < informative.count {
                let atEstimate = distribution.probabilities(logOddsRatio: log(actual.estimate))
                #expect(abs(atEstimate.reduce(0, +) - 1) < 1e-9, "seed \(seed)")
                #expect(actual.lowerBound > 0 && actual.lowerBound.isFinite, "seed \(seed)")
                #expect(actual.upperBound > 0 && actual.upperBound.isFinite, "seed \(seed)")
            }
        }
    }
}

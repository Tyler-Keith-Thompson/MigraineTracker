// Property tests: any p-values give the discoveries a naive reference does. Each test is
// self-contained; see BenjaminiHochbergTests.swift for hand-worked cases.

import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import InsightsModule

@Suite("InsightsModule: Benjamini-Hochberg properties", .timeLimit(.minutes(1)))
struct BenjaminiHochbergPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through
    // its platform-stable draws, so a failure replays from the seed in its message: swap `seeds` for
    // `Gen<UInt64>.always(<seed>)`. Up to 30 p-values, a third of them small and one in five a copy
    // of an earlier one, so ties come up, at a rate from 1% to 30%.
    // The reference is the procedure as Benjamini and Hochberg state it, read one p-value at a time:
    // a p-value is a discovery when some p-value at least as large is at most its rank among all of
    // them (how many are at most it) over the count, times the rate.
    @Test("Any p-values give the discoveries the naive reference does", .tags(.randomized))
    func anyPValuesMatchTheReference() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 200, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 0 ... 30)
            var pValues: [Double] = []
            for _ in 0 ..< count {
                if !pValues.isEmpty, generator.bernoulli(0.2) {
                    pValues.append(pValues[generator.integer(in: 0 ..< pValues.count)])
                } else if generator.bernoulli(1.0 / 3) {
                    pValues.append(generator.uniform(in: 0 ..< 0.05))
                } else {
                    pValues.append(generator.uniform(in: 0 ..< 1))
                }
            }
            let rate = generator.uniform(in: 0.01 ..< 0.3)
            func reference(_ index: Int) -> Bool {
                pValues.contains { larger in
                    let rank = pValues.filter { $0 <= larger }.count
                    return larger >= pValues[index] && larger <= Double(rank) / Double(pValues.count) * rate
                }
            }
            let expected = pValues.indices.map(reference)

            let actual = BenjaminiHochberg.discoveries(in: pValues, rate: rate)

            #expect(actual == expected, "seed \(seed)")
        }
    }
}

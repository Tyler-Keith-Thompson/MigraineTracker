import Foundation
import Generators
import PropertyBased
import Sampling
import Testing
@testable import AllWeatherChart
@testable import HistoryFeature

@Suite(.timeLimit(.minutes(1)))
struct ApartPositionsPropertyTests {
    // propertyCheck supplies only the seed; every value is drawn from a SwiftPRNG generator through its
    // platform-stable draws, so a failure replays from the seed in its message. Positions fall on whole
    // points, so some end together, and some outside the bounds; some don't all fit.
    @Test func anyPositionsStandWhereANaiveReferencePutsThem() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 500, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let positions = (0 ..< generator.integer(in: 0 ... 7)).map { _ in CGFloat(generator.integer(in: -20 ... 220)) }
            let gap = CGFloat(generator.integer(in: 0 ... 45))
            let expected = positions.spreadByTheMinMaxFormula(by: gap, within: 0 ... 200)

            let actual = positions.apart(by: gap, within: 0 ... 200)

            #expect(actual.count == expected.count, "seed \(seed)")
            #expect(zip(actual, expected).allSatisfy { abs($0 - $1) < 0.001 }, "seed \(seed)")
            let sorted = actual.sorted()
            let fitting = positions.count > 1 ? Swift.min(gap, 200 / CGFloat(positions.count - 1)) : 0
            #expect(zip(sorted, sorted.dropFirst()).allSatisfy { $1 - $0 >= fitting - 0.001 }, "seed \(seed)")
            #expect(actual.allSatisfy { (-0.001 ... 200.001).contains($0) }, "seed \(seed)")
        }
    }
}

extension [CGFloat] {
    /// The same positions worked out the slow way: less its place's gaps, each is the highest over where a
    /// run through it starts of the lowest over where the run ends of the run's mean.
    fileprivate func spreadByTheMinMaxFormula(by gap: CGFloat, within bounds: ClosedRange<CGFloat>) -> [CGFloat] {
        let room = bounds.upperBound - bounds.lowerBound
        let gap = count > 1 ? Swift.min(gap, room / CGFloat(count - 1)) : 0
        let order = indices.sorted { (self[$0], $0) < (self[$1], $1) }
        let shifted = order.enumerated().map { rank, index in self[index] - CGFloat(rank) * gap }
        let highest = bounds.upperBound - CGFloat(Swift.max(count - 1, 0)) * gap
        var positions = self
        for (rank, index) in order.enumerated() {
            let mean = (0 ... rank).map { first in
                (rank ..< count).map { last in shifted[first ... last].reduce(0, +) / CGFloat(last - first + 1) }.min() ?? 0
            }.max() ?? 0
            positions[index] = Swift.min(Swift.max(mean, bounds.lowerBound), highest) + CGFloat(rank) * gap
        }
        return positions
    }
}

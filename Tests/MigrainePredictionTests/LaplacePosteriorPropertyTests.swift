import Foundation
import Generators
import MigraineTrackerTestSupport
import PropertyBased
import Sampling
import Testing
@testable import MigrainePrediction

@Suite
struct LaplacePosteriorPropertyTests {
    // Against a naive reference: with one weight, the log posterior is a concave curve, and a golden
    // section search over a wide bracket finds its top. Newton's mode must be there, and its
    // precision the curve's negative second derivative there, taken by finite differences.
    @Test("Newton's mode of one weight is the brute-force optimum", .tags(.randomized))
    func newtonsModeIsTheBruteForceOptimum() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 1 ... 60)
            let rows = (0 ..< count).map { _ in [generator.uniform(in: -5 ..< 5)] }
            let labels = (0 ..< count).map { _ in generator.bernoulli(0.3) ? 1.0 : 0.0 }
            let weights = rows.map { _ in generator.uniform(in: 0.02 ..< 1) }
            let prior = FeaturePrior(mean: generator.uniform(in: -1 ..< 1), deviation: generator.uniform(in: 0.1 ..< 3))
            // The log posterior written out: each row's weighted log likelihood, then the prior's.
            func objective(_ value: Double) -> Double {
                var total = 0.0
                for index in rows.indices {
                    let score = rows[index][0] * value
                    total += weights[index] * (labels[index] * score - log(1 + exp(score)))
                }
                let distance = value - prior.mean
                return total - distance * distance / (2 * prior.deviation * prior.deviation)
            }
            var low = -50.0
            var high = 50.0
            let ratio = (5.0.squareRoot() - 1) / 2
            for _ in 0 ..< 200 {
                let left = high - ratio * (high - low)
                let right = low + ratio * (high - low)
                if objective(left) < objective(right) { low = left } else { high = right }
            }
            let expected = (low + high) / 2
            let step = 1e-4
            let expectedPrecision = -(objective(expected + step) - 2 * objective(expected) + objective(expected - step)) / (step * step)

            let sut = try LaplacePosterior(rows: rows, labels: labels, weights: weights, priors: [prior], start: [0])

            #expect(abs(sut.mode[0] - expected) < 1e-6, "seed \(seed)")
            #expect(abs(sut.precision.packed[0] * sut.precision.packed[0] - expectedPrecision) < 1e-3 * max(1, expectedPrecision), "seed \(seed)")
        }
    }

    // The slope is held to 1e-6, not to rounding: the search stops once the log posterior no longer
    // rises, which rounding decides some 1e-8 of slope from the top.
    // Against the sums written out, over 1 to 23 rows of 1 to 9 numbers, half of them 0: at the mode
    // the log posterior is flat in every direction, and the factor times its transpose is each row's
    // product with itself times its curvature, summed, plus the priors' precisions.
    @Test("The mode is flat and the precision is the sum of every row's own share", .tags(.randomized))
    func thePrecisionIsTheSumOfEveryRowsShare() async {
        let seeds = Generator<UInt64, Shrink.None<UInt64>>(run: { $0.next() })
        await propertyCheck(count: 100, input: seeds) { seed in
            var generator = Xoshiro256StarStar(seed: seed)
            let count = generator.integer(in: 1 ... 23)
            let width = generator.integer(in: 1 ... 9)
            let rows = (0 ..< count).map { _ in (0 ..< width).map { _ in generator.bernoulli(0.5) ? 0 : generator.uniform(in: -3 ..< 3) } }
            let labels = (0 ..< count).map { _ in generator.bernoulli(0.4) ? 1.0 : 0.0 }
            let weights = rows.map { _ in generator.uniform(in: 0.02 ..< 2) }
            let priors = (0 ..< width).map { _ in
                FeaturePrior(mean: generator.uniform(in: -1 ..< 1), deviation: generator.uniform(in: 0.1 ..< 2))
            }

            let sut = try LaplacePosterior(rows: rows, labels: labels, weights: weights, priors: priors, start: priors.map(\.mean))

            let risks = rows.map { row in 1 / (1 + exp(-zip(row, sut.mode).reduce(0) { $0 + $1.0 * $1.1 })) }
            func factor(_ row: Int, _ column: Int) -> Double { column > row ? 0 : sut.precision.packed[row * (row + 1) / 2 + column] }
            for first in 0 ..< width {
                let pull = rows.indices.reduce(0.0) { $0 + weights[$1] * (labels[$1] - risks[$1]) * rows[$1][first] }
                let prior = (sut.mode[first] - priors[first].mean) / (priors[first].deviation * priors[first].deviation)
                #expect(abs(pull - prior) < 1e-6, "seed \(seed)")
                for second in 0 ... first {
                    let shares = rows.indices.reduce(0.0) {
                        $0 + weights[$1] * risks[$1] * (1 - risks[$1]) * rows[$1][first] * rows[$1][second]
                    }
                    let expected = shares + (first == second ? 1 / (priors[first].deviation * priors[first].deviation) : 0)
                    let actual = (0 ..< width).reduce(0.0) { $0 + factor(first, $1) * factor(second, $1) }
                    #expect(abs(actual - expected) < 1e-6, "seed \(seed)")
                }
            }
        }
    }

    // Wherever the fit starts, it ends at the same mode.
    @Test func theModeDoesNotDependOnWhereTheFitStarts() throws {
        let rows: [[Double]] = (0 ..< 40).map { [Double($0 % 7) - 3, 1] }
        let labels = (0 ..< 40).map { $0 % 7 < 2 ? 1.0 : 0.0 }
        let priors = [FeaturePrior(mean: 0, deviation: 1), FeaturePrior(mean: 0, deviation: 10)]

        let near = try LaplacePosterior(rows: rows, labels: labels, weights: rows.map { _ in 1 }, priors: priors, start: [0, 0])
        let far = try LaplacePosterior(rows: rows, labels: labels, weights: rows.map { _ in 1 }, priors: priors, start: [8, -12])

        #expect(zip(near.mode, far.mode).allSatisfy { abs($0 - $1) < 1e-8 })
    }

    // A row of infinity scores every weight as not a number: the log posterior isn't one at the
    // start, so no step is taken, and the precision there isn't one either. The fit says so rather
    // than keep a mode of NaN.
    @Test func aRowNoFiniteWeightsCanScoreThrowsNotFinite() {
        let rows: [[Double]] = [[.infinity], [1], [-1]]
        let labels = [1.0, 0, 1]
        let priors = [FeaturePrior(mean: 0, deviation: 1)]

        #expect(throws: BayesianLogisticRegression.TrainingError.notFinite) {
            try LaplacePosterior(rows: rows, labels: labels, weights: rows.map { _ in 1 }, priors: priors, start: [0])
        }
    }

    // Rows of 1e200 either way: the gradient at 0 is finite, but each row adds a quarter of 1e400 to
    // the curvature, which overflows to infinity, so the precision at the mode isn't finite.
    @Test func aPrecisionThatOverflowsThrowsNotFinite() {
        let rows: [[Double]] = [[1e200], [-1e200]]
        let labels = [1.0, 0]
        let priors = [FeaturePrior(mean: 0, deviation: 1)]

        #expect(throws: BayesianLogisticRegression.TrainingError.notFinite) {
            try LaplacePosterior(rows: rows, labels: labels, weights: rows.map { _ in 1 }, priors: priors, start: [0])
        }
    }

    // Started at the mode, no step raises the log posterior by more than rounding, and every share
    // of one down to the floor lowers it or leaves it: the fit stays where it is.
    // Started far out, where the logistic is flat, a full Newton step crosses to the other side,
    // thousands of units past the mode, to a far lower log posterior; halved until it doesn't fall,
    // the fit comes back to the mode it reaches from zero.
    @Test func aStepThatLowersTheLogPosteriorIsHalved() throws {
        let rows: [[Double]] = [[1], [-1], [1], [-1], [1]]
        let labels: [Double] = [1, 0, 0, 1, 1]
        let priors = [FeaturePrior(mean: 0, deviation: 100)]
        let expected = try LaplacePosterior(rows: rows, labels: labels, weights: rows.map { _ in 1 }, priors: priors, start: [0])

        let actual = try LaplacePosterior(rows: rows, labels: labels, weights: rows.map { _ in 1 }, priors: priors, start: [40])

        #expect(abs(actual.mode[0] - expected.mode[0]) < 1e-9)
    }

    // Started at infinity the log posterior is NaN, so no step is taken, and the Hessian there is the
    // prior's alone, which factors: the weights left infinite are what throws.
    @Test func aFitLeftAtInfiniteWeightsThrowsNotFinite() {
        let rows: [[Double]] = [[1], [-1], [1]]
        let labels: [Double] = [1, 0, 0]
        let priors = [FeaturePrior(mean: 0, deviation: 1)]
        let expected = BayesianLogisticRegression.TrainingError.notFinite

        #expect(throws: expected) {
            try LaplacePosterior(rows: rows, labels: labels, weights: rows.map { _ in 1 }, priors: priors, start: [.infinity])
        }
    }

    @Test func aFitStartedAtItsModeStaysThere() throws {
        let rows: [[Double]] = (0 ..< 40).map { [Double($0 % 7) - 3, 1] }
        let labels = (0 ..< 40).map { $0 % 7 < 2 ? 1.0 : 0.0 }
        let priors = [FeaturePrior(mean: 0, deviation: 1), FeaturePrior(mean: 0, deviation: 10)]
        let expected = try LaplacePosterior(rows: rows, labels: labels, weights: rows.map { _ in 1 }, priors: priors, start: [0, 0])

        let actual = try LaplacePosterior(rows: rows, labels: labels, weights: rows.map { _ in 1 }, priors: priors, start: expected.mode)

        #expect(zip(actual.mode, expected.mode).allSatisfy { abs($0 - $1) < 1e-12 })
    }
}

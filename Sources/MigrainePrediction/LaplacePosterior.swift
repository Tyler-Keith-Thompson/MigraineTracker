import Distributions

// Newton's method on the full matrix rather than SGD or a diagonal: the log posterior of a logistic
// regression under Gaussian priors is strictly concave, so Newton's steps reach its mode in a
// handful of iterations with no learning rate or seed to choose, and the same matrix at the mode is
// the Laplace approximation's precision, which a diagonal would make overconfident wherever two
// features move together, as the pressure's changes do. A row has up to about 400
// numbers; the matrix costs O(n·d²) an iteration for the d numbers of a row, and a year of
// hours fits in about a second in an optimised build. Each step halves until the log posterior
// is finite and doesn't fall, and a step that can't get there ends the fit where it stands: rounding
// near the mode, or a row no finite weights can score, can't send it astray or take a number that
// isn't one. The mode and the matrix are checked once the fit ends, so a model is never kept with a
// weight or a precision that isn't a number. Rejected: taking the last halved step whatever it gave,
// which let a NaN through and lowered the posterior near the floor.
/// The Laplace approximation to the posterior of a logistic regression's weights under independent
/// Gaussian priors: its mode, found by Newton's method, and the Cholesky factor of the negative
/// Hessian of the log posterior there, the posterior's precision.
struct LaplacePosterior: Hashable, Sendable {
    /// The most Newton steps a fit takes.
    static let maximumIterations = 100
    /// The step at which the fit stops: when no weight moves by more than this.
    static let tolerance = 1e-10
    /// The smallest share of a Newton step the line search tries before it stops the fit.
    static let smallestStep = 1e-6

    /// The weights at the posterior's mode, one for each of a row's numbers.
    let mode: [Double]
    /// The factor of the posterior's precision at the mode.
    let precision: CholeskyFactor

    /// The posterior of the weights given `rows`, each of the same width, labelled by `labels` (1 or
    /// 0) and each counting as much of an observation as its number of `weights`, under `priors`,
    /// one for each of a row's numbers; the fit starts from `start`.
    ///
    /// - Throws: ``BayesianLogisticRegression/TrainingError/notFinite`` when the mode or the precision
    ///   at it holds a number that isn't finite, as from a row no finite weights can score.
    /// - Complexity: O(*i* · (*n* · *d*² + *d*³)) for *n* rows of *d* numbers and *i* iterations, a
    ///   handful in practice.
    init(
        rows: [[Double]],
        labels: [Double],
        weights observationWeights: [Double],
        priors: [FeaturePrior],
        start: [Double]
    ) throws(BayesianLogisticRegression.TrainingError) {
        let objective = Objective(rows: rows, labels: labels, observationWeights: observationWeights, priors: priors)
        var weights = start
        var value = objective.value(at: weights)
        for _ in 0 ..< Self.maximumIterations {
            let derivatives = objective.derivatives(at: weights)
            let step = CholeskyFactor(decomposing: derivatives.hessian, dimension: priors.count).solve(derivatives.gradient)
            guard let next = Self.lineSearch(from: weights, value: value, step: step, objective: objective) else { break }
            let moved = zip(weights, next.weights).map { abs($0 - $1) }.max() ?? 0
            weights = next.weights
            value = next.value
            if moved < Self.tolerance {
                break
            }
        }
        let precision = CholeskyFactor(decomposing: objective.derivatives(at: weights).hessian, dimension: priors.count)
        guard weights.allSatisfy(\.isFinite), precision.isValid else { throw .notFinite }
        mode = weights
        self.precision = precision
    }

    /// The weights `step` leads to from `weights`, halved until the log posterior there is finite and
    /// not below `value`, and the log posterior there; `nil` when no share down to ``smallestStep``
    /// is.
    private static func lineSearch(from weights: [Double], value: Double, step: [Double], objective: Objective) -> Point? {
        var scale = 1.0
        while scale >= smallestStep {
            let next = zip(weights, step).map { $0 + scale * $1 }
            let nextValue = objective.value(at: next)
            if nextValue.isFinite, nextValue >= value {
                return Point(weights: next, value: nextValue)
            }
            scale /= 2
        }
        return nil
    }

    /// Weights and the log posterior at them.
    private struct Point {
        let weights: [Double]
        let value: Double
    }

    /// The log posterior of the weights, up to a constant, over one set of rows, labels and priors.
    private struct Objective {
        let rows: [[Double]]
        let labels: [Double]
        /// How much of an observation each row counts.
        let observationWeights: [Double]
        let means: [Double]
        let precisions: [Double]

        init(rows: [[Double]], labels: [Double], observationWeights: [Double], priors: [FeaturePrior]) {
            self.rows = rows
            self.labels = labels
            self.observationWeights = observationWeights
            means = priors.map(\.mean)
            precisions = priors.map(\.precision)
        }

        /// The log posterior of `weights`: the log likelihood of the labels, each counting its
        /// weight, and the log prior density.
        func value(at weights: [Double]) -> Double {
            var total = 0.0
            for index in rows.indices {
                let score = rows[index].dot(weights)
                total += observationWeights[index] * (labels[index] * score - LaplacePosterior.softplus(score))
            }
            for index in weights.indices {
                let distance = weights[index] - means[index]
                total -= 0.5 * precisions[index] * distance * distance
            }
            return total
        }

        /// The gradient of the log posterior at `weights`, and its negative Hessian, by rows, a
        /// square of the weights' count.
        func derivatives(at weights: [Double]) -> Derivatives {
            let width = weights.count
            var gradient = weights.indices.map { -precisions[$0] * (weights[$0] - means[$0]) }
            var curvatures: [Double] = []
            curvatures.reserveCapacity(rows.count)
            for index in rows.indices {
                let row = rows[index]
                let probability = LogisticFunction.value(at: row.dot(weights))
                let weight = observationWeights[index]
                let residual = weight * (labels[index] - probability)
                curvatures.append(weight * probability * (1 - probability))
                for column in 0 ..< width {
                    gradient[column] += residual * row[column]
                }
            }
            var hessian = [Double](repeating: 0, count: width * width)
            for first in stride(from: 0, to: rows.count, by: Self.batch) {
                add(rows[first ..< min(first + Self.batch, rows.count)], curvatures[first...], to: &hessian, width: width)
            }
            for index in 0 ..< width {
                hessian[index * width + index] += precisions[index]
            }
            return Derivatives(gradient: gradient, hessian: hessian)
        }

        /// How many rows add to the Hessian at a time.
        private static let batch = 4

        // Nearly all of a fit's time, so four rows at a time over plain memory: the compiler does the
        // inner sum several columns at once, and the Hessian is read and written a fourth as often.
        // Each entry's sum is taken in one order, whatever the machine, so the bits are the same on
        // every platform. Rejected: Accelerate's syrk, which isn't on every platform and promises no
        // such order.
        /// Adds to the lower triangle of `hessian` the product with itself of each of `rows`, at most
        /// ``batch`` of them, times its own of `curvatures`, which begin at the first row's.
        private func add(_ rows: ArraySlice<[Double]>, _ curvatures: ArraySlice<Double>, to hessian: inout [Double], width: Int) {
            // A batch short of rows is filled with ones of zeros, which add nothing.
            var values = rows.flatMap(\.self)
            values.append(contentsOf: repeatElement(0, count: Self.batch * width - values.count))
            var weights = Array(curvatures.prefix(rows.count))
            weights.append(contentsOf: repeatElement(0, count: Self.batch - weights.count))
            hessian.withUnsafeMutableBufferPointer { hessian in
                values.withUnsafeBufferPointer { values in
                    // Neither is empty, as the intercept makes every row at least one number wide.
                    guard let entries = hessian.baseAddress, let one = values.baseAddress else { return }
                    let two = one + width
                    let three = two + width
                    let four = three + width
                    for row in 0 ..< width {
                        let first = weights[0] * one[row]
                        let second = weights[1] * two[row]
                        let third = weights[2] * three[row]
                        let fourth = weights[3] * four[row]
                        // Most indicators are 0 in every row of a batch.
                        if first == 0, second == 0, third == 0, fourth == 0 { continue }
                        let entry = entries + row * width
                        var column = 0
                        while column <= row {
                            entry[column] += (first * one[column] + second * two[column]) + (third * three[column] + fourth * four[column])
                            column &+= 1
                        }
                    }
                }
            }
        }
    }

    /// The log posterior's gradient and negative Hessian at some weights.
    private struct Derivatives {
        let gradient: [Double]
        /// By rows, its lower triangle filled.
        let hessian: [Double]
    }

    private static func softplus(_ score: Double) -> Double {
        score > 0 ? score + Fdlibm.log1p(Fdlibm.exp(-score)) : Fdlibm.log1p(Fdlibm.exp(score))
    }
}

extension [Double] {
    // By index rather than over zip's pairs: a debug build looks up the pairs' tuple type at each
    // call, and the fit calls it for every row of every step. The sum is in index order either way.
    /// The sum of the products of these numbers and `other`'s, index by index, in index order.
    func dot(_ other: [Double]) -> Double {
        indices.reduce(0) { $0 + self[$1] * other[$1] }
    }
}

/// The logistic function, 1 / (1 + e^−*x*).
enum LogisticFunction {
    // In two branches so the exponential is never of a large positive number, which would overflow
    // to infinity and give NaN where the value is 0 or 1. The exponential is fdlibm's, from
    // SwiftPRNG, so the value is the same bits on every platform.
    /// The logistic function of `score`.
    static func value(at score: Double) -> Double {
        if score >= 0 {
            return 1 / (1 + Fdlibm.exp(-score))
        }
        let exponential = Fdlibm.exp(score)
        return exponential / (1 + exponential)
    }
}

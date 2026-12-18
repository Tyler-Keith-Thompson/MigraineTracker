import Distributions
import Foundation
import Generators
import Sampling
import TrainingSetModule

// Logistic regression (charter D4): a few dozen numbers the person's own data sets, which a test can
// pin, and which train in well under a second on a year of hours. Rejected: Core ML and Create ML's
// updatable models, which are hard to reproduce in a test.
// Stochastic gradient descent over a seeded shuffle rather than Newton's method: each pass costs
// O(n·d), against O(n·d²) and a solve for Newton, and the seed makes the order, and so every weight,
// the same on every device and every run. The exponential is fdlibm's, from SwiftPRNG, so the weights
// are the same bits on every platform too.
/// How likely a migraine is to start in the 24 hours after an hour, fitted to the person's own
/// training examples.
///
/// **Features.** Each example's ``/TrainingSetModule/TrainingExample/Features`` become twice the
/// numbers of the model's ``FeatureSet``: its features (the weather's and the barometer's pressure
/// level and changes over 1, 3, 6, 12 and 24 hours, and with the conditions how each of the
/// weather's other conditions changed over 3, 6, 12 and 24 hours and the precipitation's hour and
/// totals over those hours), each standardized to its distance from the mean of the examples that
/// have it, in standard deviations, held to 5 either side, and 0 when it is missing; then, for each
/// feature, 1 when it is missing and 0 when it isn't. A missing number is never guessed: its
/// indicator says it is missing, and the model learns what that means. A number that didn't vary
/// over the examples (a feature none had, or all had alike, or the indicator of one all had or none
/// did) is 0 in every row, so its weight stays 0 and a value the training never saw moves no
/// prediction. The means, deviations and which numbers varied are kept with the model, so a
/// prediction scales its features as the training did.
///
/// **Fitting.** The weights and the intercept start at 0. Each of ``epochs`` passes goes through the
/// examples in an order shuffled from the one before by a SwiftPRNG `Xoshiro256StarStar` seeded with
/// `seed`, each pass shuffling with `shuffle(_:)`. For each example, with *p* the model's probability
/// and *y* the label as 1 or 0, every weight *w* moves by −η (*c* (*p* − *y*) *x* + λ *w*) and the
/// intercept by −η *c* (*p* − *y*), where *x* is the example's number for the weight, λ is
/// ``regularization``, and the learning rate η is ``initialLearningRate`` divided by the number of
/// the pass, counting from 1. *c* weighs the labels so each counts as much in total: *n* / (2
/// *n*₊) for an example labelled `true` and *n* / (2 *n*₋) for one labelled `false`, of *n* examples,
/// *n*₊ of them `true`. Hours before a migraine are rare, and without the weights the model would
/// learn to say no to every hour. A fit needs ``minimumMigraineHours`` examples labelled `true`.
///
/// The same examples, in the same order, and the same seed give the same model on every platform.
public struct LogisticRegression: Hashable, Sendable {
    // MT-52, the item that brought the model.
    /// The seed the app fits with: a fixed one, so the person's model is the same each time it is
    /// fitted to the same history.
    public static let seed: UInt64 = 52
    /// How many passes the fit makes through the examples.
    public static let epochs = 30
    /// The learning rate of the first pass, which the *k*th divides by *k*.
    public static let initialLearningRate = 0.01
    /// How hard each step pulls the weights toward 0 (the L2 penalty), which keeps a feature that
    /// happens to line up with a few migraines from taking a large weight.
    public static let regularization = 0.001
    // A whole day before one migraine: with fewer, each hour before a migraine weighs hundreds of
    // times more than one that isn't (n / 2n₊ over a year of hours), so the model learns those few
    // hours' noise rather than what comes before migraines. Rejected: as many as the weights a row
    // has (90 with the conditions) or five migraines' worth (120), which a history begun after most
    // of the migraines logged, as the first weather fill's 90 days often is, would keep from the
    // model for months.
    /// How many examples labelled `true`, hours before a migraine, a fit needs.
    public static let minimumMigraineHours = 24

    /// Which of an hour's features the model weighs.
    let featureSet: FeatureSet
    /// How the features are scaled before they're weighed.
    let scaler: StandardScaler
    /// One weight for each of a scaled row's numbers.
    let weights: [Double]
    /// The intercept.
    let bias: Double

    /// The model of `featureSet` fitted to `examples`, with `seed` ordering each pass.
    ///
    /// - Parameters:
    ///   - examples: The examples to learn from, in the order the first pass shuffles.
    ///   - featureSet: Which of each example's features the model weighs.
    ///   - seed: The seed of the generator that shuffles the examples; ``seed`` unless given.
    /// - Throws: ``TrainingError/noExamples`` when `examples` is empty,
    ///   ``TrainingError/oneLabel`` when they all have the same label, which leaves nothing to tell
    ///   apart, ``TrainingError/tooFewMigraineHours`` when fewer than ``minimumMigraineHours`` are
    ///   labelled `true`, and ``TrainingError/notFinite`` when a feature is infinite or not a number.
    /// - Complexity: O(*e* · *n*) for *n* examples and *e* ``epochs``.
    public init(
        fitting examples: some Collection<TrainingExample>,
        featureSet: FeatureSet,
        seed: UInt64 = LogisticRegression.seed
    ) throws(TrainingError) {
        guard !examples.isEmpty else { throw .noExamples }
        let labels = examples.map { $0.label ? 1.0 : 0.0 }
        let positives = labels.reduce(0, +)
        guard positives > 0, positives < Double(labels.count) else { throw .oneLabel }
        guard positives >= Double(Self.minimumMigraineHours) else { throw .tooFewMigraineHours }
        let vectors = examples.map { FeatureVector($0.features, set: featureSet) }
        // One number that isn't finite would make every weight NaN after its first step.
        guard vectors.allSatisfy(\.isFinite) else { throw .notFinite }
        let scaler = StandardScaler(fitting: vectors, count: featureSet.count)
        let rows = vectors.map(scaler.row)
        let total = Double(labels.count)
        let labelWeights = (negative: total / (2 * (total - positives)), positive: total / (2 * positives))
        var generator = Xoshiro256StarStar(seed: seed)
        var order = Array(rows.indices)
        var weights = [Double](repeating: 0, count: scaler.width)
        var bias = 0.0
        for epoch in 0 ..< Self.epochs {
            generator.shuffle(&order)
            let rate = Self.initialLearningRate / Double(epoch + 1)
            for index in order {
                let row = rows[index]
                let error = Self.sigmoid(Self.score(row, weights: weights, bias: bias)) - labels[index]
                let gradient = (labels[index] == 1 ? labelWeights.positive : labelWeights.negative) * error
                for column in weights.indices {
                    weights[column] -= rate * (gradient * row[column] + Self.regularization * weights[column])
                }
                bias -= rate * gradient
            }
        }
        self.init(featureSet: featureSet, scaler: scaler, weights: weights, bias: bias)
    }

    /// A model of the feature set, scaler, weights and intercept given, as a stored model holds them.
    init(featureSet: FeatureSet, scaler: StandardScaler, weights: [Double], bias: Double) {
        self.featureSet = featureSet
        self.scaler = scaler
        self.weights = weights
        self.bias = bias
    }

    /// The probability the model gives a migraine starting in the 24 hours after an hour of
    /// `features`.
    ///
    /// - Parameter features: The hour's weather features.
    /// - Returns: A probability from 0 to 1.
    /// - Complexity: O(1).
    public func probability(of features: TrainingExample.Features) -> Double {
        Self.sigmoid(Self.score(scaler.row(FeatureVector(features, set: featureSet)), weights: weights, bias: bias))
    }

    // By index rather than over zip's pairs: the fit calls it for every example of every pass, and a
    // debug build looks up the pairs' tuple type at each call, behind a lock that tasks fitting at
    // once contend for. The sum is the same, in the same order.
    /// The weighted sum of `row` and the intercept.
    private static func score(_ row: [Double], weights: [Double], bias: Double) -> Double {
        row.indices.reduce(bias) { $0 + weights[$1] * row[$1] }
    }

    // In two branches so the exponential is never of a large positive number, which would overflow
    // to infinity and give NaN where the probability is 0 or 1.
    /// The logistic function of `score`.
    static func sigmoid(_ score: Double) -> Double {
        if score >= 0 {
            return 1 / (1 + Fdlibm.exp(-score))
        }
        let exponential = Fdlibm.exp(score)
        return exponential / (1 + exponential)
    }
}

extension LogisticRegression {
    /// Why a model couldn't be fitted.
    public enum TrainingError: Error, Hashable, Sendable {
        /// There were no examples to learn from.
        case noExamples
        /// Every example had the same label, so there was nothing to tell apart.
        case oneLabel
        /// Fewer than ``LogisticRegression/minimumMigraineHours`` examples were hours before a
        /// migraine.
        case tooFewMigraineHours
        /// A feature was infinite or not a number.
        case notFinite
    }
}

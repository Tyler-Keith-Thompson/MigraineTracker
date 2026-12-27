import Distributions
import TrainingSetModule

// A Bayesian logistic regression (charter D4) rather than the penalised one fitted by SGD it
// replaced: a few dozen numbers the person's own data sets, which a test can pin, and which say
// from the first migraine both a risk and how little that one migraine can say. The priors carry
// what the studies agree on (FeaturePrior) until the person's own hours outweigh them. No seed:
// Newton's method visits the examples in their order, so the same examples give the same bits.
// The rare hours before a migraine aren't weighed up: that would count each of them several times
// over and make the posterior as sure as many more migraines would; the levels compare with the
// person's usual chance instead (RiskLevel). Rejected: the
// variational approximation (iterative, no closed-form check), and a diagonal Laplace precision,
// overconfident where the pressure's changes move together.
/// How likely a migraine is to start in the 24 hours after an hour, fitted to the person's own
/// training examples, with the posterior's spread.
///
/// **Features.** Each example's ``/TrainingSetModule/TrainingExample/Features`` become twice two
/// hundred and fifteen numbers, however few migraines are logged: each feature standardized to its
/// distance from the mean of the examples that have it, in standard deviations, held to 5 either side,
/// 0 when missing; then, for each, 1 when it is missing and 0 when it isn't. A number that didn't vary
/// over the examples is 0 in every row and left out of the fit, so a value the training never saw
/// moves no prediction. What the person logged before the hour keeps its own scale, 0 for nothing
/// logged, and has no indicators.
///
/// **Fitting.** Each hour counts its ``/TrainingSetModule/TrainingExample/weight`` of a day's 24th.
/// The weights have independent Gaussian priors on that scale: for a few numbers of the pressure and
/// the weather ahead a small mean in the direction the studies found and a deviation of 0.5, for the
/// rest of those a mean of 0 and a deviation of 0.25, and for the intercept a wide one. The numbers of
/// every other source share one small variance a group, which grows with the attacks the examples hold,
/// so a few attacks let no chance pattern of theirs through. The posterior's mode is
/// found by Newton's method; the posterior is approximated by the Gaussian around it whose precision
/// is the log posterior's negative Hessian there (the Laplace approximation).
///
/// **Predicting.** For an hour's row *x*, the linear predictor has mean *μ* = *w*·*x* and variance
/// *s*² = *x*ᵀ Σ *x*. The risk is the mean of the logistic over it, by the probit approximation,
/// σ(*μ* / √(1 + π *s*² / 8)), its median σ(*μ*), which the level reads, and its 80% interval
/// σ(*μ* ± 1.2816 *s*). The person's usual chance is the mean risk over the hours fitted.
///
/// The same examples, in the same order, give the same model on every platform.
public struct BayesianLogisticRegression: Hashable, Sendable {
    // A day of hours: the 24 before a first migraine, or a day of ordinary ones, are the fewest a
    // usual chance can be told from at all.
    /// How many examples a fit needs.
    public static let minimumHours = 24
    // An hour's label says whether a migraine came in the 24 hours after it, so the next hour's
    // says nearly the same, and one migraine labels a day of hours alike: counted as 24 separate
    // observations, it would make the posterior as sure as 24 migraines would, and a model of a
    // week of hours call chance weather high. Each hour counts a 24th, so a day counts once, as the
    // labels' window is a day wide (its autocorrelation sums to about 24 hours). The example's own
    // weight, how much an hour without an entry can be trusted, multiplies it; it is no class
    // weighting.
    /// How much of an observation an ordinary hour counts: a 24th, so a day of hours counts once.
    static let observationWeight = 1 / Double(TrainingSet.defaultHorizonInHours)
    /// The standard normal quantile of 0.9: the 80% interval's half width, in deviations.
    static let intervalQuantile = 1.2815515655446004

    /// How the features are scaled before they're weighed.
    let scaler: StandardScaler
    /// The posterior's mode: one weight for each of a scaled row's numbers that varied, in order,
    /// then the intercept.
    let weights: [Double]
    /// The factor of the posterior's precision, in the order of ``weights``.
    let precision: CholeskyFactor
    /// The mean risk over the hours fitted.
    let usualProbability: Double

    /// The model fitted to `examples`.
    ///
    /// - Parameter examples: The examples to learn from, in order.
    /// - Throws: ``TrainingError/tooFewHours`` when there are fewer than ``minimumHours`` examples,
    ///   ``TrainingError/oneLabel`` when they all have the same label, which leaves nothing to tell
    ///   apart, and ``TrainingError/notFinite`` when a feature is infinite or not a number, or the
    ///   fit's mode or precision holds a number that isn't finite.
    /// - Complexity: O(*i* · (*n* · *d*² + *d*³)) for *n* examples of *d* numbers that varied and the
    ///   handful of Newton iterations *i*.
    public init(fitting examples: some Collection<TrainingExample>) throws(TrainingError) {
        guard examples.count >= Self.minimumHours else { throw .tooFewHours }
        let labels = examples.map { $0.label ? 1.0 : 0.0 }
        let positives = labels.reduce(0, +)
        guard positives > 0, positives < Double(labels.count) else { throw .oneLabel }
        let vectors = examples.map { FeatureVector($0.features) }
        guard vectors.allSatisfy(\.isFinite) else { throw .notFinite }
        let scaler = StandardScaler(fitting: vectors)
        // A day of hours before an attack is the attack as the fit sees it, however many entries it
        // was logged as and however much of its day the history holds.
        let attacks = positives * Self.observationWeight
        let priors = FeaturePrior.priors(varying: scaler.varies, attacks: attacks) + [FeaturePrior.intercept]
        let rows = vectors.map(scaler.activeRow)
        let rate = positives / Double(labels.count)
        // From the priors' means and the person's own rate, a step or two from the mode.
        let start = priors.dropLast().map(\.mean) + [Fdlibm.log(rate / (1 - rate))]
        let weights = examples.map { $0.weight * Self.observationWeight }
        let posterior = try LaplacePosterior(rows: rows, labels: labels, weights: weights, priors: priors, start: start)
        let usual = rows.map { Self.risk(of: $0, weights: posterior.mode, precision: posterior.precision).probability }
        self.init(
            scaler: scaler,
            weights: posterior.mode,
            precision: posterior.precision,
            usualProbability: usual.reduce(0, +) / Double(usual.count)
        )
    }

    /// A model of the parts given, as a stored model holds them.
    init(scaler: StandardScaler, weights: [Double], precision: CholeskyFactor, usualProbability: Double) {
        self.scaler = scaler
        self.weights = weights
        self.precision = precision
        self.usualProbability = usualProbability
    }

    /// The risk the model gives a migraine starting in the 24 hours after an hour of `features`.
    ///
    /// - Parameters:
    ///   - features: The hour's features, the forecast's hours after it included.
    ///   - migrainesLogged: How many migraines the person has logged.
    /// - Returns: The risk, its interval, the usual chance and how sure it is.
    /// - Complexity: O(*d*²) for the *d* numbers that varied.
    public func risk(of features: TrainingExample.Features, migrainesLogged: Int) -> MigraineRisk {
        let prediction = Self.risk(of: scaler.activeRow(FeatureVector(features)), weights: weights, precision: precision)
        return MigraineRisk(
            probability: prediction.probability,
            median: prediction.median,
            interval: prediction.interval,
            usualProbability: usualProbability,
            migrainesLogged: migrainesLogged
        )
    }

    /// The risk of the active row `row` under the posterior of mode `weights` and precision factor
    /// `precision`: the probit-approximated mean, the median and the 80% interval.
    static func risk(of row: [Double], weights: [Double], precision: CholeskyFactor) -> Prediction {
        let mean = row.dot(weights)
        let variance = precision.quadraticForm(row)
        let deviation = variance.squareRoot()
        let probability = LogisticFunction.value(at: mean / (1 + Double.pi * variance / 8).squareRoot())
        let lower = LogisticFunction.value(at: mean - intervalQuantile * deviation)
        let upper = LogisticFunction.value(at: mean + intervalQuantile * deviation)
        return Prediction(probability: probability, median: LogisticFunction.value(at: mean), interval: lower ... upper)
    }
}

extension BayesianLogisticRegression {
    /// A row's predictive risk: the probit-approximated mean of the logistic over the posterior, its
    /// median σ(*μ*), and its 80% interval.
    struct Prediction {
        let probability: Double
        let median: Double
        let interval: ClosedRange<Double>
    }
}

extension BayesianLogisticRegression {
    /// Why a model couldn't be fitted.
    public enum TrainingError: Error, Hashable, Sendable {
        /// There were fewer than ``BayesianLogisticRegression/minimumHours`` examples.
        case tooFewHours
        /// Every example had the same label, so there was nothing to tell apart.
        case oneLabel
        /// A feature was infinite or not a number, or the fit came to a mode or a precision that was.
        case notFinite
    }
}

extension StandardScaler {
    /// The row the posterior reads for `vector`: the numbers of its scaled row that varied over the
    /// training examples, in order, then 1 for the intercept.
    func activeRow(_ vector: FeatureVector) -> [Double] {
        let full = row(vector)
        return full.indices.filter { varies[$0] }.map { full[$0] } + [1]
    }
}

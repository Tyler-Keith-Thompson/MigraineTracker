import Foundation
import TrainingSetModule

// No risk at all before the first migraine (MT-66): there is nothing of the person's own to weigh
// the priors against, and a general rule standing in called too many days high. From the first one
// on, the Bayesian model gives a risk and says through its interval how little one migraine says
// (MT-89). An enum case for what the history lacks, rather than a throwing or failable init, so the
// stored model keeps it (and isn't fitted again at every risk while it waits) and the screen can say
// what it waits for.
/// What works out the risk: the model fitted to the person's history from their first migraine on,
/// and what it lacks until then. The model weighs the pressure and what follows it alone until
/// ``conditionFeaturesMigraines`` are logged, and the weather's other conditions, the air, the
/// context beyond the weather and the Health data the person shares too from then on.
public enum MigrainePredictor: Hashable, Sendable, Codable {
    /// No model can be fitted yet, for want of this.
    case insufficientData(InsufficientData)
    /// The model fitted to the person's history.
    case bayesianLogisticRegression(BayesianLogisticRegression)

    /// How many migraines the person logs before the model is fitted.
    public static let migrainesNeeded = 1

    // Thirty: the conditions, the air, the context and Health add a hundred and four features to the
    // pressure's twenty-two, and fitted to a few migraines, which any weather's hours before them
    // can tell apart from the rest, the many columns let chance weather stand out even under their
    // tight priors. Thirty migraines give about 720 hours before one, and the chance pattern of a
    // few migraines no longer stands out. Rejected: the conditions from the first fit, with the
    // priors alone holding them back.
    /// How many migraines the person logs before the model weighs the weather's other conditions, the
    /// air, the context and Health beside the pressure (``FeatureSet/pressureAndConditions``); with
    /// fewer it weighs the pressure alone (``FeatureSet/pressure``).
    public static let conditionFeaturesMigraines = 30

    // Every way a fit with a migraine fails comes to too few hours: fewer than the minimum, or none
    // before a migraine (the history began after them), or none without one after it. The last is
    // told apart when it is only that the logging is too new: a label says whether a migraine came in
    // the day after its hour, so until a day has passed since the logging's start every hour fitted
    // is one a migraine followed (too few of them, or of one label), and the person waits a day
    // rather than for hours of weather. With no example at all the weather is what is missing.
    // Hours without a negative that reach a day past the start (frequent migraines) stay
    // migraineHours. Only a fit of both labels can fail notFinite, and an all-migraine one never gets that
    // far, so the rule needs no case for it.
    /// The predictor for a person who has logged `migrainesLogged` migraines and began logging at
    /// `loggingStart`: the model fitted to the ``trainable(_:loggingStart:)`` part of `examples` once
    /// they number ``migrainesNeeded`` or more and it can be fitted
    /// (``BayesianLogisticRegression/init(fitting:featureSet:)``); ``InsufficientData/migraines(remaining:)``
    /// with fewer migraines; ``InsufficientData/loggingTooRecent`` when the fit fails for too few
    /// hours or one label and the trainable examples, at least one of them, are all labelled `true`
    /// and before a day past `loggingStart`; and
    /// ``InsufficientData/migraineHours`` when the examples can't be fitted otherwise.
    ///
    /// - Parameters:
    ///   - examples: The training examples of the person's history.
    ///   - migrainesLogged: How many migraines the person has logged.
    ///   - loggingStart: When the person began logging: the start of their earliest entry of any
    ///     kind.
    /// - Complexity: That of the fit, and O(1) with fewer migraines than ``migrainesNeeded``.
    public init(examples: some Collection<TrainingExample>, migrainesLogged: Int, loggingStart: Date) {
        let featureSet: FeatureSet = migrainesLogged >= Self.conditionFeaturesMigraines ? .pressureAndConditions : .pressure
        guard migrainesLogged >= Self.migrainesNeeded else {
            self = .insufficientData(.migraines(remaining: Self.migrainesNeeded - migrainesLogged))
            return
        }
        let trainable = Self.trainable(examples, loggingStart: loggingStart)
        do {
            self = .bayesianLogisticRegression(try BayesianLogisticRegression(fitting: trainable, featureSet: featureSet))
        } catch where Self.loggingIsTooRecent(trainable, loggingStart: loggingStart) {
            self = .insufficientData(.loggingTooRecent)
        } catch {
            self = .insufficientData(.migraineHours)
        }
    }

    /// Whether `trainable` holds a migraine's hours but no hour without one after it, and none a day
    /// or more past `loggingStart`, when one would be.
    private static func loggingIsTooRecent(_ trainable: [TrainingExample], loggingStart: Date) -> Bool {
        let dayAfterStart = loggingStart.addingTimeInterval(TimeInterval(TrainingSet.defaultHorizonInHours) * 60 * 60)
        return !trainable.isEmpty && trainable.allSatisfy { $0.label && $0.hour < dayAfterStart }
    }

    // A logged migraine is known; a migraine-free hour before the person began logging isn't: they
    // may well have had one and not logged it. So an hour from before the start counts only when a
    // logged entry followed it, as the hours before the first migraine are, and otherwise says
    // nothing either way. Rejected: leaving every hour before the start out, which would leave the
    // first migraine no hour before it, and so no risk until the second.
    /// The examples a model may learn from, in their order: every one from `loggingStart` on, and
    /// one before it only when it is labelled `true`.
    ///
    /// - Parameters:
    ///   - examples: The training examples of the person's history.
    ///   - loggingStart: When the person began logging.
    /// - Returns: The examples to fit to.
    /// - Complexity: O(*n*) for *n* examples.
    public static func trainable(_ examples: some Collection<TrainingExample>, loggingStart: Date) -> [TrainingExample] {
        examples.filter { $0.label || $0.hour >= loggingStart }
    }
}

import TrainingSetModule

// No risk at all until the model fits, by the owner's call: a general rule standing in before it
// (a 6 hPa drop in a day meaning high) called too many days high for a person it knew nothing of.
// An enum case for what the history lacks, rather than a throwing or failable init, so the stored
// model keeps it (and isn't fitted again at every risk while it waits) and the screen can say what
// it waits for. Rejected: a typed error from the init, which a caller would map back to the same
// value; and an Optional model, whose nil couldn't tell too few migraines from too few hours.
/// What works out the risk: the model fitted to the person's history once they have logged
/// ``migrainesNeeded`` migraines and the history holds enough hours before them, and what it lacks
/// until then. The model weighs the pressure alone until ``conditionFeaturesMigraines`` are logged,
/// and the weather's other conditions, the air, the context beyond the weather and the Health data the
/// person shares too from then on.
public enum MigrainePredictor: Hashable, Sendable, Codable {
    /// No model can be fitted yet, for want of this.
    case insufficientData(InsufficientData)
    /// The model fitted to the person's history.
    case logisticRegression(LogisticRegression)

    /// How many migraines the person logs before the model is fitted.
    public static let migrainesNeeded = 5

    // Thirty: the conditions, the air, the context and Health add a hundred features to the
    // pressure's twelve, and fitted to a few migraines, which any weather's hours before them can tell apart
    // from the rest, a model of forty-five (the conditions alone) called many hours of weather
    // unrelated to migraines high. Thirty migraines give about 720 hours before one, about three for
    // each of the 224 weights a row with everything has, and the chance pattern of a few migraines
    // no longer stands out; the values that are always missing (the pollen outside Europe, the
    // calendar or the Health kinds the person didn't share, the holidays outside the US) never vary
    // and are held at zero, so they weigh nothing. The context stays out of the pressure's set too: the time of day
    // and week alone would let a model of five migraines learn the hours they happened to start at.
    // Rejected: the conditions
    // from the first fit (with the penalty alone, which didn't keep them from fitting the noise); a
    // stronger penalty, which would shrink the pressure's weights too; and a count of hours before
    // migraines rather than of migraines, as the hours of one migraine are alike and count as one.
    /// How many migraines the person logs before the model weighs the weather's other conditions, the
    /// air, the context and Health beside the pressure (``FeatureSet/pressureAndConditions``); with fewer it weighs the pressure
    /// alone (``FeatureSet/pressure``).
    public static let conditionFeaturesMigraines = 30

    // Every way a fit with enough migraines fails comes to too few hours before them: no examples or
    // none before a migraine (the history began after them), or fewer than the minimum. Features
    // that aren't finite the training set never gives.
    /// The predictor for a person who has logged `migrainesLogged` migraines: the model fitted to
    /// `examples` with `seed` once they number ``migrainesNeeded`` or more and the examples can be
    /// fitted (``LogisticRegression/init(fitting:featureSet:seed:)``: both labels, at least
    /// ``LogisticRegression/minimumMigraineHours`` before a migraine, every feature finite);
    /// ``InsufficientData/migraines(remaining:)`` with fewer migraines, and
    /// ``InsufficientData/migraineHours`` when the examples can't be fitted. The model weighs the
    /// pressure alone below ``conditionFeaturesMigraines`` migraines, and the conditions too from
    /// there.
    ///
    /// - Parameters:
    ///   - examples: The training examples of the person's history.
    ///   - migrainesLogged: How many migraines the person has logged.
    ///   - seed: The seed the model is fitted with; ``LogisticRegression/seed`` unless given.
    /// - Complexity: O(*e* · *n*) for *n* examples and *e* ``LogisticRegression/epochs``, and O(1)
    ///   with fewer migraines than ``migrainesNeeded``.
    public init(examples: some Collection<TrainingExample>, migrainesLogged: Int, seed: UInt64 = LogisticRegression.seed) {
        let featureSet: FeatureSet = migrainesLogged >= Self.conditionFeaturesMigraines ? .pressureAndConditions : .pressure
        guard migrainesLogged >= Self.migrainesNeeded else {
            self = .insufficientData(.migraines(remaining: Self.migrainesNeeded - migrainesLogged))
            return
        }
        guard let model = try? LogisticRegression(fitting: examples, featureSet: featureSet, seed: seed) else {
            self = .insufficientData(.migraineHours)
            return
        }
        self = .logisticRegression(model)
    }
}

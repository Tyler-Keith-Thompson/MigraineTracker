import TrainingSetModule

/// What works out the risk: the model fitted to the person's history once they have logged
/// ``migrainesNeeded`` migraines, and ``PressureDropRule`` until then (charter D4). The model weighs
/// the pressure alone until ``conditionFeaturesMigraines`` are logged, and the weather's other
/// conditions too from then on.
public enum MigrainePredictor: Hashable, Sendable, Codable {
    /// The general rule, which stands in for the model.
    case pressureDropRule
    /// The model fitted to the person's history.
    case logisticRegression(LogisticRegression)

    /// How many migraines the person logs before the model is fitted.
    public static let migrainesNeeded = 5

    // Thirty: the conditions add thirty-three features to the pressure's twelve, and fitted to a
    // few migraines, which any weather's hours before them can tell apart from the rest, a model of
    // forty-five called many hours of weather unrelated to migraines high. Thirty migraines give
    // about 720 hours before one, eight for each of the ninety weights a row with the conditions
    // has, and the chance pattern of a few migraines no longer stands out. Rejected: the conditions
    // from the first fit (with the penalty alone, which didn't keep them from fitting the noise); a
    // stronger penalty, which would shrink the pressure's weights too; and a count of hours before
    // migraines rather than of migraines, as the hours of one migraine are alike and count as one.
    /// How many migraines the person logs before the model weighs the weather's other conditions
    /// beside the pressure (``FeatureSet/pressureAndConditions``); with fewer it weighs the pressure
    /// alone (``FeatureSet/pressure``).
    public static let conditionFeaturesMigraines = 30

    // A fit that fails falls back to the rule rather than throwing: with five migraines logged the
    // examples can still hold too few hours before a migraine (the history began after them), and the
    // person should still see a risk. MigraineRisk says the rule decided, so the screen can say why.
    /// The predictor for a person who has logged `migrainesLogged` migraines: the model fitted to
    /// `examples` with `seed` once they number ``migrainesNeeded`` or more and the examples can be
    /// fitted (``LogisticRegression/init(fitting:featureSet:seed:)``: both labels, at least
    /// ``LogisticRegression/minimumMigraineHours`` before a migraine, every feature finite), and the
    /// rule otherwise. The model weighs the pressure alone below ``conditionFeaturesMigraines``
    /// migraines, and the conditions too from there.
    ///
    /// - Parameters:
    ///   - examples: The training examples of the person's history.
    ///   - migrainesLogged: How many migraines the person has logged.
    ///   - seed: The seed the model is fitted with; ``LogisticRegression/seed`` unless given.
    /// - Complexity: O(*e* · *n*) for *n* examples and *e* ``LogisticRegression/epochs``, and O(1)
    ///   with fewer migraines than ``migrainesNeeded``.
    public init(examples: some Collection<TrainingExample>, migrainesLogged: Int, seed: UInt64 = LogisticRegression.seed) {
        let featureSet: FeatureSet = migrainesLogged >= Self.conditionFeaturesMigraines ? .pressureAndConditions : .pressure
        guard migrainesLogged >= Self.migrainesNeeded,
              let model = try? LogisticRegression(fitting: examples, featureSet: featureSet, seed: seed) else {
            self = .pressureDropRule
            return
        }
        self = .logisticRegression(model)
    }

    /// The risk in the 24 hours after an hour of `features`, for a person who has logged
    /// `migrainesLogged` migraines.
    ///
    /// - Parameters:
    ///   - features: The weather features of the hour.
    ///   - migrainesLogged: How many migraines the person has logged.
    /// - Complexity: O(1).
    public func risk(for features: TrainingExample.Features, migrainesLogged: Int) -> MigraineRisk {
        switch self {
        case .pressureDropRule:
            return MigraineRisk(level: PressureDropRule.level(for: features), basis: .pressureDropRule, migrainesLogged: migrainesLogged)
        case .logisticRegression(let model):
            let probability = model.probability(of: features)
            return MigraineRisk(
                level: RiskLevel(probability: probability),
                basis: .logisticRegression(probability: probability),
                migrainesLogged: migrainesLogged
            )
        }
    }
}

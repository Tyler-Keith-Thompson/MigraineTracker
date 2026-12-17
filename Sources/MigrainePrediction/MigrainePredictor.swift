import TrainingSetModule

/// What works out the risk: the model fitted to the person's history once they have logged
/// ``migrainesNeeded`` migraines, and ``PressureDropRule`` until then (charter D4).
public enum MigrainePredictor: Hashable, Sendable, Codable {
    /// The general rule, which stands in for the model.
    case pressureDropRule
    /// The model fitted to the person's history.
    case logisticRegression(LogisticRegression)

    /// How many migraines the person logs before the model is fitted.
    public static let migrainesNeeded = 5

    // A fit that fails falls back to the rule rather than throwing: with five migraines logged the
    // examples can still hold too few hours before a migraine (the history began after them), and the
    // person should still see a risk. MigraineRisk says the rule decided, so the screen can say why.
    /// The predictor for a person who has logged `migrainesLogged` migraines: the model fitted to
    /// `examples` with `seed` once they number ``migrainesNeeded`` or more and the examples can be
    /// fitted (``LogisticRegression/init(fitting:seed:)``: both labels, at least
    /// ``LogisticRegression/minimumMigraineHours`` before a migraine, every feature finite), and the
    /// rule otherwise.
    ///
    /// - Parameters:
    ///   - examples: The training examples of the person's history.
    ///   - migrainesLogged: How many migraines the person has logged.
    ///   - seed: The seed the model is fitted with; ``LogisticRegression/seed`` unless given.
    /// - Complexity: O(*e* · *n*) for *n* examples and *e* ``LogisticRegression/epochs``, and O(1)
    ///   with fewer migraines than ``migrainesNeeded``.
    public init(examples: some Collection<TrainingExample>, migrainesLogged: Int, seed: UInt64 = LogisticRegression.seed) {
        guard migrainesLogged >= Self.migrainesNeeded, let model = try? LogisticRegression(fitting: examples, seed: seed) else {
            self = .pressureDropRule
            return
        }
        self = .logisticRegression(model)
    }

    /// The risk in the 24 hours after an hour of `features`, for a person who has logged
    /// `migrainesLogged` migraines.
    ///
    /// - Parameters:
    ///   - features: The pressure features of the hour.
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

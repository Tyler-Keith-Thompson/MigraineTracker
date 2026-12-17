/// The risk of a migraine in the next 24 hours, and what decided it.
public struct MigraineRisk: Hashable, Sendable {
    /// What decided a risk.
    public enum Basis: Hashable, Sendable {
        /// ``PressureDropRule``, which stands in until the model can be fitted.
        case pressureDropRule
        /// The model fitted to the person's own history, which gave the probability.
        case logisticRegression(probability: Double)
    }

    /// How likely a migraine is.
    public let level: RiskLevel
    /// What decided the level.
    public let basis: Basis
    /// How many migraines the person had logged when the risk was worked out.
    public let migrainesLogged: Int

    /// A risk of `level`, decided by `basis`, with `migrainesLogged` migraines logged.
    ///
    /// - Parameters:
    ///   - level: How likely a migraine is.
    ///   - basis: What decided the level.
    ///   - migrainesLogged: How many migraines the person had logged.
    public init(level: RiskLevel, basis: Basis, migrainesLogged: Int) {
        self.level = level
        self.basis = basis
        self.migrainesLogged = migrainesLogged
    }
}

/// The risk of a migraine in the next 24 hours, as the model fitted to the person's own history
/// gives it.
public struct MigraineRisk: Hashable, Sendable {
    /// How likely a migraine is: the level ``probability`` falls in.
    public let level: RiskLevel
    /// The probability the model gave.
    public let probability: Double
    /// How many migraines the person had logged when the risk was worked out.
    public let migrainesLogged: Int

    /// The risk of `probability`, with `migrainesLogged` migraines logged.
    ///
    /// - Parameters:
    ///   - probability: The probability the model gave, from 0 to 1.
    ///   - migrainesLogged: How many migraines the person had logged.
    public init(probability: Double, migrainesLogged: Int) {
        level = RiskLevel(probability: probability)
        self.probability = probability
        self.migrainesLogged = migrainesLogged
    }
}

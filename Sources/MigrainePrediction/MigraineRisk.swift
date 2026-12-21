/// The risk of a migraine in the next 24 hours, as the model fitted to the person's own history
/// gives it, with how sure it is.
public struct MigraineRisk: Hashable, Sendable {
    /// How likely a migraine is against the person's usual chance: the level ``median`` falls in by
    /// ``usualProbability``.
    public let level: RiskLevel
    /// The chance of a migraine in the next 24 hours: the mean of the model's probability over its
    /// posterior.
    public let probability: Double
    /// The median of the model's probability over its posterior: the chance at the posterior's mode.
    public let median: Double
    /// The 80% interval of the probability: the model gives a chance below its lower end, and one
    /// above its upper end, one time in ten each.
    public let interval: ClosedRange<Double>
    /// The person's usual chance of a migraine in the 24 hours after an hour: the mean risk over the
    /// hours the model was fitted to.
    public let usualProbability: Double
    /// How sure the risk is, from how wide ``interval`` is.
    public let certainty: RiskCertainty
    /// How many migraines the person had logged when the risk was worked out.
    public let migrainesLogged: Int
    /// Whether the weather around the hour looks like the weather around the person's episodes, and
    /// how: what explains the risk in the person's own terms.
    public let match: MigraineMatch

    // The level from the median rather than the mean: an hour of weather the history never held
    // has a wide interval, and the mean of the logistic over a wide interval leans toward one half
    // whichever way the weights point, so unfamiliar weather the priors call protective would read
    // as a raised risk. The median is where the weights point; the interval and How sure say how far
    // to trust it. Rejected: the lower end of the interval (a level that falls as doubt grows, so
    // more migraines would raise every level).
    /// The risk of `probability`, its median `median`, its interval `interval` and the usual chance
    /// `usualProbability`, with `migrainesLogged` migraines logged, and the weather's `match` with
    /// the episodes'.
    ///
    /// - Parameters:
    ///   - probability: The chance of a migraine, from 0 to 1.
    ///   - median: The median of the chance over the posterior, from 0 to 1, which the level reads.
    ///   - interval: Its 80% interval.
    ///   - usualProbability: The person's usual chance.
    ///   - migrainesLogged: How many migraines the person had logged.
    ///   - match: How the weather around the hour compares with the episodes'; ``MigraineMatch/cannotCompareYet``
    ///     unless given, as a model alone compares nothing.
    public init(
        probability: Double,
        median: Double,
        interval: ClosedRange<Double>,
        usualProbability: Double,
        migrainesLogged: Int,
        match: MigraineMatch = .cannotCompareYet
    ) {
        level = RiskLevel(probability: median, usualProbability: usualProbability)
        certainty = RiskCertainty(interval: interval)
        self.probability = probability
        self.median = median
        self.interval = interval
        self.usualProbability = usualProbability
        self.migrainesLogged = migrainesLogged
        self.match = match
    }

    // The match beside the risk rather than in its own case of RiskAssessment: the model's risk is the
    // answer and the match its explanation, so the one never shows without the other. Rejected: a
    // dictionary of matches beside the assessments, which could name a kind the assessments don't.
    /// The same risk, explained by `match`.
    ///
    /// - Parameter match: How the weather around the hour compares with the episodes'.
    /// - Returns: The risk with `match`.
    public func matching(_ match: MigraineMatch) -> MigraineRisk {
        MigraineRisk(
            probability: probability,
            median: median,
            interval: interval,
            usualProbability: usualProbability,
            migrainesLogged: migrainesLogged,
            match: match
        )
    }
}

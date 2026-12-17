/// What working out the migraine risk came to: a case for each answer a screen can show.
public enum RiskAssessment: Hashable, Sendable {
    /// The risk for the next 24 hours.
    case risk(MigraineRisk)
    /// The history holds no weather reading recent enough to tell the risk from.
    case noRecentWeather
    /// The history or the migraine log couldn't be read.
    case unavailable

    /// The risk's level, or `nil` when there is no risk to tell.
    public var level: RiskLevel? {
        switch self {
        case .risk(let risk): risk.level
        case .noRecentWeather, .unavailable: nil
        }
    }
}

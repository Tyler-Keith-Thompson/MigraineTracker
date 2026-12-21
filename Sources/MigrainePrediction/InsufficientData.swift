/// What the person's history lacks before a model can be fitted to it. Until it has it, no risk is
/// worked out.
public enum InsufficientData: Hashable, Sendable, Codable {
    /// Fewer than ``MigrainePredictor/migrainesNeeded`` migraines are logged, and `remaining` more
    /// are needed.
    case migraines(remaining: Int)
    /// A migraine is logged, but the history holds too few hours to fit to: fewer than
    /// ``BayesianLogisticRegression/minimumHours`` from the logging's start on and before the
    /// migraines, or none in the day before a migraine.
    case migraineHours
    /// A migraine is logged, but the person began logging less than a day before the last hour
    /// fitted: no hour since then has been followed by a day without one, so nothing tells the hours
    /// before a migraine apart from the rest yet.
    case loggingTooRecent
}

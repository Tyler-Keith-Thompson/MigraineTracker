/// What the person's history lacks before a model can be fitted to it. Until it has it, no risk is
/// worked out.
public enum InsufficientData: Hashable, Sendable, Codable {
    /// Fewer than ``MigrainePredictor/migrainesNeeded`` migraines are logged, and `remaining` more
    /// are needed.
    case migraines(remaining: Int)
    /// Enough migraines are logged, but the history holds too few hours of weather before them to
    /// fit to: fewer than ``LogisticRegression/minimumMigraineHours``.
    case migraineHours
}

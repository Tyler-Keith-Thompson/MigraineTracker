/// How a stage of work ended, as a span's ``TelemetryAttribute/outcome`` says it.
public enum StageOutcome: String, CaseIterable, Sendable {
    /// The stage finished.
    case success
    /// The stage threw an error other than `CancellationError`.
    case failure
    /// The stage was cancelled.
    case cancelled
}

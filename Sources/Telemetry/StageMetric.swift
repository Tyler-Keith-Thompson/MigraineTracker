/// The labels of the metrics a stage of work records.
public enum StageMetric {
    /// A `Timer` of how long each stage took, under the ``TelemetryAttribute/stage`` dimension.
    public static let duration = "stage.duration"
    /// A `Counter` of a stage's failures, under the ``TelemetryAttribute/stage`` and
    /// ``TelemetryAttribute/errorCase`` dimensions.
    public static let failures = "stage.failures"
}

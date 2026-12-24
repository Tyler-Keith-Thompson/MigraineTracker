/// The attribute keys a span or a metric of the app's work may carry, and the only ones a backend
/// sends.
///
/// Each value is a name from the app's code (a stage's, an outcome's, an error's case) or what is
/// said of the app and the device (its version, the system's version, the kind of device), never a
/// value from the person's data: no time, place, reading, kind of pain, count of entries or Health
/// type.
public enum TelemetryAttribute: String, CaseIterable, Sendable {
    /// The stage of work a span or a metric measures, such as "Working out the risk".
    case stage
    /// How the stage ended: one of ``StageOutcome``'s raw values.
    case outcome
    /// The case of the error a stage failed with, such as "WeatherHistoryError.networkFailure"
    /// (``ErrorCase``).
    case errorCase = "error.case"
    /// The app's version and build, such as "1.0 (42)".
    case appVersion = "app.version"
    /// The system's name and version, such as "iOS 26.2".
    case osVersion = "os.version"
    /// The kind of device: "iPhone", "iPad", "Apple Watch", "Mac" or "Other".
    case deviceFamily = "device.family"
}

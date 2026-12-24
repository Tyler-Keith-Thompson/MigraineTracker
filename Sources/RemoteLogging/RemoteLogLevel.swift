public import FeatureFlags

/// The least severe level of the app's log entries sent to Axiom: notice, or lower for a while to
/// chase a bug.
///
/// Notice, error and fault entries go at every level; info entries go from ``info`` down, and
/// debug entries at ``debug`` alone.
public enum RemoteLogLevel: String, Codable, CaseIterable, Sendable, FlagValueConvertible {
    /// Notice, error and fault entries.
    case notice
    /// Info entries too.
    case info
    /// Debug entries too: every level the app logs at.
    case debug
}

extension FeatureFlag where Value == RemoteLogLevel {
    // A string a vendor answers with, so PostHog serves it as a multivariate flag whose variants
    // are named as the cases are; a variant of another name reads as the default.
    /// The least severe level sent to Axiom, `remote-log-level`: notice unless a vendor answers
    /// `info` or `debug`.
    public static var remoteLogLevel: Self {
        FeatureFlag("remote-log-level", default: .notice)
    }
}

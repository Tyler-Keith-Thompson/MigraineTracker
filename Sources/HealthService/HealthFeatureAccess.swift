/// Whether the person has been asked to let the app read Health data for its predictions.
///
/// HealthKit never says which kinds they allowed, so this says only whether they were asked.
public enum HealthFeatureAccess: Hashable, Sendable {
    /// The device keeps no Health data.
    case unavailable
    /// The person hasn't been asked about every kind yet, or HealthKit can't say.
    case notRequested
    /// The person has been asked about every kind; the app reads what they allowed.
    case requested
}

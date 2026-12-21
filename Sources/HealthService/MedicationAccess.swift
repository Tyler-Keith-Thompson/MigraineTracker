/// Which of their medications the person lets the app read the doses of.
///
/// HealthKit asks about medications one by one, in a sheet of its own, and tells the app only the
/// ones the person picked, so a person who picked none can't be told apart from one never asked.
public enum MedicationAccess: Hashable, Sendable {
    /// The device keeps no Health data, or a restriction keeps the app from it.
    case unavailable
    /// The person shares no medication with the app: they picked none, or haven't been asked yet.
    case noneShared
    /// The person shares `count` medications, one or more.
    case shared(count: Int)
}

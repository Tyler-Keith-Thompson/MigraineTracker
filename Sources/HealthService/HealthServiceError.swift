/// Why the Health service couldn't write or read headaches.
public enum HealthServiceError: Error, Sendable, Hashable {
    /// The device keeps no Health data, or a restriction on it forbids the app's use of it.
    case unavailable
    /// The person hasn't let the app write headaches: they refused, turned it off in the Health
    /// app, or haven't been asked yet.
    case notAuthorized
    /// HealthKit couldn't ask the person, or say whether they had been asked.
    case cannotAuthorize
    /// HealthKit couldn't save the headache.
    case cannotSave
    /// HealthKit couldn't delete the headache.
    case cannotDelete
    /// HealthKit couldn't read the headaches.
    case cannotRead
}

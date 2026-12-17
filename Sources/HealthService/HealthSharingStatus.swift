/// Whether the person has let the app write a type of Health data, as HealthKit's
/// `HKAuthorizationStatus` reports it.
package enum HealthSharingStatus: Sendable, Hashable {
    /// The person hasn't been asked yet.
    case notDetermined
    /// The person refused, or turned it off later in the Health app.
    case denied
    /// The person let the app write it.
    case authorized
}

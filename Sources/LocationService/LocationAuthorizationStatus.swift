/// Whether the person has let the app use their location, as Core Location's
/// `CLAuthorizationStatus` reports it.
public enum LocationAuthorizationStatus: Sendable, Hashable {
    /// The person hasn't been asked yet.
    case notDetermined
    /// A restriction on the device, such as parental controls, forbids access, or the device has
    /// no location services.
    case restricted
    /// The person refused access, or turned location services off.
    case denied
    /// The person let the app use their location while it is in use.
    case authorizedWhenInUse
}

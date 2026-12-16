/// Why the location service gave no location.
public enum LocationError: Error, Sendable, Hashable {
    /// The person hasn't allowed the app to use their location, or a restriction forbids it.
    case notAuthorized
    /// The device couldn't tell where it is.
    case unavailable
}

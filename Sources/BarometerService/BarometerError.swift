/// Why the barometer gives no more readings.
public enum BarometerError: Error, Sendable, Hashable {
    /// The device has no barometer.
    case unavailable
    /// The person refused motion access, or a restriction on the device forbids it.
    case notAuthorized
}

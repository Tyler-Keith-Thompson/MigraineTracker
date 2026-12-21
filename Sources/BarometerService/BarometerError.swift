/// Why the barometer gives no more readings.
public enum BarometerError: Error, Sendable, Hashable {
    /// The device has no barometer the app records: none at all, or an iPad's, which counts as none.
    case unavailable
    /// The person refused motion access, or a restriction on the device forbids it.
    case notAuthorized
}

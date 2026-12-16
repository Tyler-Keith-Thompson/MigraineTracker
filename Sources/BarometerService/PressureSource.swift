/// Where a pressure reading came from.
public enum PressureSource: String, Sendable, Hashable, Codable {
    /// The device's own barometer.
    case barometer
}

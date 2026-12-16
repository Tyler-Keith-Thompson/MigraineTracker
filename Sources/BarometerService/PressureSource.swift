/// Where a pressure reading came from.
public enum PressureSource: String, Sendable, Hashable, Codable {
    /// The device's own barometer: the pressure at the phone's height, which changes with the
    /// person's altitude as well as with the weather.
    case barometer
    /// A national weather source: the pressure reduced to sea level near the person, which changes
    /// only with the weather.
    case weather
}

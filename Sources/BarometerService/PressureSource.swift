/// Where a pressure reading came from.
public enum PressureSource: String, Sendable, Hashable, Codable {
    /// The device's own barometer: the pressure at the phone's height, which changes with the
    /// person's altitude as well as with the weather.
    case barometer
    /// A national weather source: the pressure reduced to sea level near the person, which changes
    /// only with the weather.
    case weather
    /// The weather source's forecast of the sea-level pressure near the person, for an hour still to
    /// come.
    ///
    /// The pressure history never keeps one, so no series read from it holds one.
    case forecast
}

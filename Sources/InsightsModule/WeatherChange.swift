// Which way a part of the weather went, the common ground of an early sign's event and what the
// summary of the latest episodes says: an early sign over a day and a summary's change over 6 hours
// that say the temperature fell say the same thing to the person.
/// A way a part of the weather went that both an early sign and the summary of the latest episodes
/// can say: the pressure fell, the temperature fell or the humidity rose.
public enum WeatherChange: CaseIterable, Hashable, Sendable {
    /// The pressure fell.
    case pressureFell
    /// The temperature fell.
    case temperatureFell
    /// The humidity rose.
    case humidityRose
}

extension Exposure {
    /// The change the event says the weather made, or `nil` for one that isn't a fall of the pressure
    /// or the temperature or a rise of the humidity.
    public var weatherChange: WeatherChange? {
        switch self {
        case .weatherPressureFellOverDay, .weatherPressureFellFast, .barometerPressureFellFast: .pressureFell
        case .temperatureFellOverDay: .temperatureFell
        case .humidityRoseOverDay: .humidityRose
        default: nil
        }
    }
}

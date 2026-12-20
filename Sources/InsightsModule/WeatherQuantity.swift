/// A part of the weather whose changes an early look reads around each episode: the weather
/// source's sea-level pressure, the temperature or the relative humidity.
public enum WeatherQuantity: CaseIterable, Hashable, Sendable {
    /// The weather source's sea-level pressure, in hectopascals.
    case pressure
    /// The temperature, in degrees Celsius.
    case temperature
    /// The relative humidity, in percentage points.
    case humidity

    // About what a person notices: half a hectopascal is under the semidiurnal tide's swing, a degree
    // is under what a thermometer's rounding hides, and three points of humidity are under what a
    // forecast rounds to. A smaller change would be called a fall or a rise when it is noise.
    /// The change, in the quantity's unit, under which it counts as steady: 0.5 hPa, 1 °C or 3
    /// percentage points.
    public var steadyBelow: Double {
        switch self {
        case .pressure: 0.5
        case .temperature: 1
        case .humidity: 3
        }
    }

    // A card names a change from about what a person feels rather than what the instruments resolve:
    // a hectopascal, two degrees, five points of humidity. A smaller one can be rare at its hour (a
    // still night makes any wobble rare) and still be nothing a person would notice.
    /// The smallest change before an episode that its card names; a smaller one held steady,
    /// whatever its rate.
    public var smallestNotableChange: Double {
        switch self {
        case .pressure: 1
        case .temperature: 2
        case .humidity: 5
        }
    }
}

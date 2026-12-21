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
    /// The smallest change a card or a summary names; a smaller one held steady, whatever its rate.
    public var smallestNotableChange: Double {
        switch self {
        case .pressure: 1
        case .temperature: 2
        case .humidity: 5
        }
    }

    // One span a quantity, so every card reads its changes over the same hours and two cards can be
    // read side by side. Twelve hours for the pressure span a whole cycle of its twice-daily tide, so
    // the tide can't make a change; six for the temperature and the humidity hold a front's turn
    // without the whole day's swing.
    /// The hours a change in it is read over, on a card and in a summary: 12 for the pressure, 6 for
    /// the temperature and the humidity.
    public var span: Int {
        switch self {
        case .pressure: 12
        case .temperature, .humidity: 6
        }
    }
}

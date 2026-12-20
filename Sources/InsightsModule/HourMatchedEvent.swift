// Early-look-only rather than more Exposure cases: an Exposure is a yes or a no at the one hour
// before an episode, which the case-crossover compares with the same hour in other weeks, while
// these count anywhere in the hours after the logged time, as the time logged is only roughly when
// the pain began; and the pressure's low is the person's own tenth percentile, which no fixed
// threshold holds. Adding them to the case-crossover would also widen its Benjamini-Hochberg family
// and change the patterns it already finds.
//
// The thresholds: a fall of 3 °C in 3 hours or 5 °C in 6 is what a forecast calls a sharp cooling,
// past the evening's usual slide where the matched hour doesn't already hold it; 10 humidity points
// in 3 hours or 15 in 6 is a turn from dry to damp air a person feels; 3 hPa over 12 hours is a
// front's fall, and 12 hours span a whole cycle of the pressure's twice-daily tide, so the tide
// can't make it. The three together at one hour take about half of each alone over 6 hours (1.5 hPa,
// 3 °C, 10 points), as all three at once is already rare. Each is then compared with the person's
// ordinary days at the same hour, so how ordinary it is there says the rest.
/// A change in the weather an early look checks for around each episode: at any hour from the logged
/// time through ``hoursAfter`` after it, against the person's ordinary days through the same hours
/// from the same clock hour, so the day's own rhythm doesn't count.
public enum HourMatchedEvent: CaseIterable, Hashable, Sendable {
    /// The weather source's sea-level pressure fell 3 hPa or more over 12 hours.
    case pressureFellOverTwelveHours
    /// The weather source's sea-level pressure stood at or below the person's own tenth percentile
    /// of it.
    case pressureLow
    /// The temperature dropped 3 °C or more over 3 hours.
    case temperatureDroppedOverThreeHours
    /// The temperature dropped 5 °C or more over 6 hours.
    case temperatureDroppedOverSixHours
    /// The relative humidity rose 10 percentage points or more over 3 hours.
    case humidityRoseOverThreeHours
    /// The relative humidity rose 15 percentage points or more over 6 hours.
    case humidityRoseOverSixHours
    /// Over the same 6 hours, the pressure fell 1.5 hPa or more, the temperature dropped 3 °C or
    /// more and the humidity rose 10 points or more.
    case pressureFellAsAirCooledAndDampened

    /// How many hours after the logged one the event may come in: 24 for the pressure's low, which
    /// says where the pressure bottoms out, 8 for the rest.
    public var hoursAfter: Int {
        self == .pressureLow ? 24 : 8
    }

    /// The part of the weather the event is a change in, or `nil` for the three together.
    public var quantity: WeatherQuantity? {
        switch self {
        case .pressureFellOverTwelveHours, .pressureLow: .pressure
        case .temperatureDroppedOverThreeHours, .temperatureDroppedOverSixHours: .temperature
        case .humidityRoseOverThreeHours, .humidityRoseOverSixHours: .humidity
        case .pressureFellAsAirCooledAndDampened: nil
        }
    }

    /// The hours the change is measured over: 12, 3 or 6; `nil` for the low, which is a level.
    public var hours: Int? {
        switch self {
        case .pressureFellOverTwelveHours: 12
        case .temperatureDroppedOverThreeHours, .humidityRoseOverThreeHours: 3
        case .temperatureDroppedOverSixHours, .humidityRoseOverSixHours, .pressureFellAsAirCooledAndDampened: 6
        case .pressureLow: nil
        }
    }

    /// The size of change the event needs, as a magnitude in its quantity's unit; `nil` for the low,
    /// whose level is the person's own, and for the three together, which need one of each.
    public var threshold: Double? {
        switch self {
        case .pressureFellOverTwelveHours, .temperatureDroppedOverThreeHours: 3
        case .temperatureDroppedOverSixHours: 5
        case .humidityRoseOverThreeHours: 10
        case .humidityRoseOverSixHours: 15
        case .pressureLow, .pressureFellAsAirCooledAndDampened: nil
        }
    }
}

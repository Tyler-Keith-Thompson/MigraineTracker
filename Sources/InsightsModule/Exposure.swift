import Foundation

// A short list, each with a threshold a person can picture, rather than every feature the model
// reads: each event tested is one more chance of a pattern that is only chance, which the false
// discovery rate then has to pay for, and a card must say in one sentence what the event was.
// Rejected: the weekend and the time of day, which the matching itself holds equal (each control is
// the same hour of the same weekday), so no matched set could ever tell them apart; the daylight,
// which changes too little in the four weeks around an episode to compare; and the model's own
// weights, which on standardised, correlated features say little a person could act on.
/// An event that may come before an episode, as a yes or a no at the hour before it starts: the
/// candidates Insights tests.
///
/// Each reads one feature of a ``/TrainingSetModule/TrainingExample`` at the hour and compares it with
/// a fixed ``threshold``, in the unit the training example gives it in. An hour without that
/// feature, as when the barometer wasn't recording or the person hasn't let the app read their
/// calendar, has no answer, and is left out rather than counted as a no.
public enum Exposure: CaseIterable, Hashable, Sendable {
    /// The weather source's sea-level pressure fell 6 hPa or more over the 24 hours before.
    case weatherPressureFellOverDay
    /// The weather source's sea-level pressure rose 6 hPa or more over the 24 hours before.
    case weatherPressureRoseOverDay
    /// The weather source's sea-level pressure fell 3 hPa or more over the 3 hours before.
    case weatherPressureFellFast
    /// The phone barometer's pressure where the person was fell 3 hPa or more over the 3 hours before.
    case barometerPressureFellFast
    /// The phone barometer's pressure where the person was rose 3 hPa or more over the 3 hours before.
    case barometerPressureRoseFast
    /// The temperature rose 5 °C or more over the 24 hours before.
    case temperatureRoseOverDay
    /// The temperature fell 5 °C or more over the 24 hours before.
    case temperatureFellOverDay
    /// The relative humidity rose 20 percentage points or more over the 24 hours before.
    case humidityRoseOverDay
    /// The gusts picked up by 20 km/h or more over the 12 hours before.
    case gustsPickedUp
    /// 10 mm or more of rain or snow fell over the 24 hours before.
    case wetDay
    /// The US Air Quality Index stood at 101 or more, unhealthy for sensitive groups.
    case unhealthyAir
    /// Fine particles (PM2.5) stood at 35.5 µg/m³ or more, the EPA's breakpoint for sensitive groups.
    case fineParticles
    /// Ozone stood at 140 µg/m³ or more, about the EPA's 70 parts per billion.
    case ozone
    /// The pollen of any plant the air quality source models stood at 50 grains/m³ or more.
    case pollen
    /// The person's local solar time moved 2 hours or more over the 72 hours before: travel across
    /// time zones.
    case timeZoneShift
    /// The ground's height where the person was changed 500 m or more over the 24 hours before.
    case elevationChange
    /// The day held 6 or more hours booked in the person's calendar.
    case busyDay
    /// The next day held 6 or more hours booked in the person's calendar.
    case dayBeforeBusyDay
    /// The day was a public holiday.
    case publicHoliday

    /// Where the event is read from.
    public enum Source: Hashable, Sendable {
        /// The weather source's hourly weather where the person is: its sea-level pressure and its
        /// other conditions.
        case weather
        /// The phone's barometer at the person's spot, which records only while the app is open.
        case barometer
        /// The air quality source's hourly air.
        case airQuality
        /// The locations the readings carry, and the ground's height the weather source gives.
        case location
        /// How busy the person's calendar is, once they let the app read it.
        case calendar
        /// The public holidays where the person is.
        case holidays
    }

    /// Where the event is read from.
    public var source: Source {
        switch self {
        case .weatherPressureFellOverDay, .weatherPressureRoseOverDay, .weatherPressureFellFast,
             .temperatureRoseOverDay, .temperatureFellOverDay, .humidityRoseOverDay, .gustsPickedUp, .wetDay:
            .weather
        case .barometerPressureFellFast, .barometerPressureRoseFast:
            .barometer
        case .unhealthyAir, .fineParticles, .ozone, .pollen:
            .airQuality
        case .timeZoneShift, .elevationChange:
            .location
        case .busyDay, .dayBeforeBusyDay:
            .calendar
        case .publicHoliday:
            .holidays
        }
    }

    /// The size the feature must reach, as a magnitude in the unit the training example gives it
    /// in: hectopascals for a pressure, degrees Celsius for a temperature's change, percentage
    /// points for the humidity's, kilometers an hour for the gusts, millimeters for the rain, the
    /// index for the air quality index, micrograms per cubic meter for a pollutant, grains per cubic
    /// meter for pollen, hours for the solar time, meters for the height, and hours booked for the
    /// calendar; `nil` for a holiday, which is or isn't one.
    public var threshold: Double? {
        switch self {
        case .weatherPressureFellOverDay, .weatherPressureRoseOverDay: 6
        case .weatherPressureFellFast, .barometerPressureFellFast, .barometerPressureRoseFast: 3
        case .temperatureRoseOverDay, .temperatureFellOverDay: 5
        case .humidityRoseOverDay, .gustsPickedUp: 20
        case .wetDay: 10
        case .unhealthyAir: 101
        case .fineParticles: 35.5
        case .ozone: 140
        case .pollen: 50
        case .timeZoneShift: 2
        case .elevationChange: 500
        case .busyDay, .dayBeforeBusyDay: 6
        case .publicHoliday: nil
        }
    }
}

extension Exposure {
    /// Where the event stands in `allCases`, which orders events that tie.
    var order: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}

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
    /// The barometer's pressure where the person was fell 3 hPa or more over the 3 hours before, on
    /// one device family at one place (unknown when the device or the place changed).
    case barometerPressureFellFast
    /// The barometer's pressure where the person was rose 3 hPa or more over the 3 hours before, on
    /// one device family at one place (unknown when the device or the place changed).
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
    // The Health events last, so the order of the others, which breaks ties, stays as it was.
    // Each measurement against the person's own usual value (``/TrainingSetModule/TrainingExample/HealthBaselines``)
    // rather than a fixed one: what is low for one person's heart rate variability is high for
    // another's. Rejected: the exercise minutes (most people's usual day holds none, so a share of it
    // says nothing, and the steps already say how active the day was) and the State of Mind's valence
    // (logged by hand now and then, more often on a bad day than a good one, so whether a control
    // hour has an answer would depend on the mood it records).
    /// The person's main sleep before the hour, the longest session of sleep that ended in the 18
    /// hours up to it, lasted under 6 hours.
    case shortSleep
    /// The heart rate variability stood 20% or more below the person's usual.
    case lowHeartRateVariability
    /// The resting heart rate stood 5 beats a minute or more above the person's usual.
    case highRestingHeartRate
    /// The wrist temperature during sleep stood 0.5 °C or more above the person's usual.
    case raisedWristTemperature
    /// The person had 3 or more alcoholic drinks in the 24 hours up to the hour; answered only once
    /// they have a usual number of drinks, as a day without a log reads as none only then.
    case alcoholicDrinks
    /// The person had 200 mg or more of caffeine above their usual in the day before.
    case extraCaffeine
    /// The person took half their usual steps or fewer in the day before.
    case fewerSteps
    /// A menstrual flow record started on the day, by the hour, for a person who kept track in the
    /// 60 days before it.
    case menstrualFlow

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
        /// The Health data the person lets the app read.
        case health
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
        case .shortSleep, .lowHeartRateVariability, .highRestingHeartRate, .raisedWristTemperature, .alcoholicDrinks, .extraCaffeine,
             .fewerSteps, .menstrualFlow:
            .health
        }
    }

    /// The size the feature must reach, as a magnitude in the unit the training example gives it
    /// in: hectopascals for a pressure, degrees Celsius for a temperature's change, percentage
    /// points for the humidity's, kilometers an hour for the gusts, millimeters for the rain, the
    /// index for the air quality index, micrograms per cubic meter for a pollutant, grains per cubic
    /// meter for pollen, hours for the solar time, meters for the height, hours booked for the
    /// calendar, hours asleep, beats a minute above the usual for the resting heart rate, degrees
    /// Celsius above the usual for the wrist temperature, drinks, milligrams above the usual for the
    /// caffeine, and a percentage below the usual for the heart rate variability and the steps;
    /// `nil` for a holiday or a flow day, which is or isn't one.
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
        case .publicHoliday, .menstrualFlow: nil
        case .shortSleep: 6
        case .lowHeartRateVariability: 20
        case .highRestingHeartRate: 5
        case .raisedWristTemperature: 0.5
        case .alcoholicDrinks: 3
        case .extraCaffeine: 200
        case .fewerSteps: 50
        }
    }

    // A period comes about every 28 days, so an episode's controls 4 weeks either side of a flow day
    // fall on flow days too, and those pairs, matched on the cycle as well as the weekday, would hide
    // the very pattern the event looks for. Rejected: every week for it (a migraine on each first
    // day of a period reads as no more often than its 4-week controls), controls a cycle and a half
    // away (5 to 6 weeks, past the span over which the season and habits hold), and leaving the
    // flow out (menstrual migraine is common enough to look for). A cycle far from 28 days still
    // overmatches at 3 weeks only for a 21-day one, at the edge of what counts as regular.
    /// The weeks before and after an episode whose pairs of controls compare it for the event: 1
    /// through 4, or 1 through 3 for a flow day.
    var controlWeeks: [Int] {
        self == .menstrualFlow ? Array(CaseCrossover.controlWeeks.dropLast()) : CaseCrossover.controlWeeks
    }
}

extension Exposure {
    /// Where the event stands in `allCases`, which orders events that tie.
    var order: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}

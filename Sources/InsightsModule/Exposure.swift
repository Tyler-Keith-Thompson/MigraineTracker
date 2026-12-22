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
    // The detail Health holds past the eight above, each with the threshold and where it comes
    // from. Each answers only where the hour reads what it needs, whatever its value, or what came
    // before its day, as the eight do. Rejected: an event for every kind Health reads (each one more
    // chance of a pattern that is only chance, which the false discovery rate pays for), one per
    // prodrome symptom (each is noted rarely), the diastolic pressure beside the systolic (they move
    // together), the energy, carbohydrates, protein and fat eaten (no named trigger the sugar and the
    // gap between meals don't cover), and high blood glucose (no trigger the literature names).
    // Late nights and lie-ins: the "sleep disturbance" and "sleeping late" of Kelman's trigger survey
    // (Cephalalgia 2007); 1.5 hours is past the night-to-night spread of most people's timing.
    /// The night of the hour's day began 1.5 hours or more after the person's usual bedtime;
    /// answered only from noon on their clock.
    case lateBedtime
    /// The night of the hour's day ended 1.5 hours or more after the person's usual wake time;
    /// answered only from noon on their clock.
    case lateWaking
    // Poor sleep in the trigger surveys (Kelman 2007); 30% is past the night-to-night spread of a
    // wearable's staging.
    /// The night of the hour's day held 30% or more less deep sleep than the person's usual;
    /// answered only from noon on their clock, where the night and the usual recorded stages.
    case lessDeepSleep
    // Sleep apnea headache (ICHD-3 10.1.4) needs 5 events an hour; a rise of as many over the
    // person's usual is the same count.
    /// The breathing disturbances during the night of the hour's day stood 5 an hour or more above
    /// the person's usual; answered only from noon on their clock.
    case moreBreathingDisturbances
    // Dietary sodium and headache (Amer et al., BMJ Open 2014, the DASH-Sodium trial); 1,000 mg is
    // about half a teaspoon of salt over the person's usual day.
    /// The person logged 1,000 mg or more of sodium above their usual in the day before; answered only
    /// on a day with sodium logged.
    case extraSodium
    // Foods as triggers in the trigger surveys (Kelman 2007); 50 g of sugar is about a can and a half
    // of soda over the person's usual day.
    /// The person logged 50 g or more of sugar above their usual in the day before; answered only on a
    /// day with sugar logged.
    case extraSugar
    // Fasting and skipped meals, among the triggers most often named (Kelman 2007). From 10:00 to
    // 22:00 on the person's clock, so the night's fast doesn't count, and only for a person who
    // keeps a food log, as a day without one says nothing.
    /// 6 hours or more had passed since the person last logged food, at an hour from 10:00 to 21:00
    /// on their clock, for a person who logged food on at least 5 of the 7 days before the hour's
    /// day.
    case longTimeWithoutFood
    // Water deprivation as a migraine trigger (Blau et al., Headache 2004); half the usual, as the amounts
    // a person logs vary by how carefully they log.
    /// The person logged half their usual water or less in the day before, none counting as 0;
    /// answered only for a person who logged water on at least 5 of the 7 days before the hour's
    /// day.
    case lessWater
    // A rise in blood pressure and headache (ICHD-3 10.3, for much higher readings); 10 mmHg is past
    // the day-to-day spread of home readings.
    /// The latest systolic blood pressure in the day before stood 10 mmHg or more above the person's
    /// usual.
    case raisedBloodPressure
    // Hypoglycemia as a trigger (Kelman 2007's not eating); under 70 mg/dL is the American Diabetes
    // Association's level 1 hypoglycemia.
    /// The latest blood glucose in the day before was under 70 mg/dL.
    case lowBloodGlucose
    // A high heart rate notification marks a spike at rest; answered only on a day the heart was
    // measured, as the watch notes none without it.
    /// A high heart rate notification came in the day before, on a day the person's heart rate was
    /// measured.
    case highHeartRateNotification
    // Noise among the environmental triggers (Friedman and De Ver Dye, Headache 2009); 80 dBA is the
    // WHO's level for safe listening over a working week.
    /// The person's headphones averaged 80 dBA or more over the day before.
    case loudHeadphones
    // Bright light among the triggers people name (Kelman 2007); 6 is where the WHO's UV
    // index calls the sun high.
    /// The highest UV index the person was out in over the day before reached 6 or more.
    case highUVIndex
    // The fall in estrogen after ovulation, which the estrogen withdrawal account of menstrual
    // migraine (Somerville, Neurology 1972) names at mid-cycle too.
    /// An ovulation test was positive in the 2 days up to the hour, for a person who took a test in
    /// the 60 days before those.
    case positiveOvulationTest
    // The premonitory phase the person may notice a day before an attack: fatigue, mood and appetite
    // changes, nausea and aches (Giffin et al., Neurology 2003; Schulte and May, Brain 2016). One
    // event rather than one per symptom, as each is noted rarely.
    /// The person noted fatigue, a change in mood or appetite, nausea, or an ache or pain in the day
    /// before; answered only for a person who noted a symptom in the 60 days before that.
    case prodromeSymptoms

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
             .fewerSteps, .menstrualFlow, .lateBedtime, .lateWaking, .lessDeepSleep, .moreBreathingDisturbances, .extraSodium, .extraSugar,
             .longTimeWithoutFood, .lessWater, .raisedBloodPressure, .lowBloodGlucose, .highHeartRateNotification, .loudHeadphones,
             .highUVIndex, .positiveOvulationTest, .prodromeSymptoms:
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
    /// hours later than the usual for a bedtime or a wake time, a percentage below the usual for the
    /// deep sleep and the water, events an hour above the usual for the breathing disturbances,
    /// milligrams of sodium and grams of sugar above the usual, hours since food, millimeters of
    /// mercury above the usual for the blood pressure, milligrams a deciliter for the blood glucose,
    /// A-weighted decibels for the headphones and the index for the UV; `nil` for a holiday, a flow
    /// day, a high heart rate notification, a positive ovulation test or a prodrome symptom, which is
    /// or isn't one.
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
        case .lateBedtime, .lateWaking: 1.5
        case .lessDeepSleep: 30
        case .moreBreathingDisturbances: 5
        case .extraSodium: 1_000
        case .extraSugar: 50
        case .longTimeWithoutFood: 6
        case .lessWater: 50
        case .raisedBloodPressure: 10
        case .lowBloodGlucose: 70
        case .highHeartRateNotification, .positiveOvulationTest, .prodromeSymptoms: nil
        case .loudHeadphones: 80
        case .highUVIndex: 6
        }
    }

    // A period comes about every 28 days, so an episode's controls 4 weeks either side of a flow day
    // fall on flow days too, and those pairs, matched on the cycle as well as the weekday, would hide
    // the very pattern the event looks for. Rejected: every week for it (a migraine on each first
    // day of a period reads as no more often than its 4-week controls), controls a cycle and a half
    // away (5 to 6 weeks, past the span over which the season and habits hold), and leaving the
    // flow out (menstrual migraine is common enough to look for). A cycle far from 28 days still
    // overmatches at 3 weeks only for a 21-day one, at the edge of what counts as regular.
    // Ovulation comes once a cycle too, so the same holds for a positive test.
    /// The weeks before and after an episode whose pairs of controls compare it for the event: 1
    /// through 4, or 1 through 3 for a flow day or a positive ovulation test.
    var controlWeeks: [Int] {
        Self.cyclical.contains(self) ? Array(CaseCrossover.controlWeeks.dropLast()) : CaseCrossover.controlWeeks
    }

    /// The events that come about once a cycle.
    private static let cyclical: Set<Exposure> = [.menstrualFlow, .positiveOvulationTest]
}

extension Exposure {
    /// Where the event stands in `allCases`, which orders events that tie.
    var order: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }
}

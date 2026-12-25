import CalendarService
import TrainingSetModule

/// One hour's features as the regression reads them: the numbers of a ``FeatureSet`` in a fixed
/// order, each `nil` when the history doesn't have it.
///
/// The order is the weather series' pressure level and its changes over 1, 3, 6, 12 and 24 hours,
/// then the barometer's, the same six, all in hectopascals; the barometer's are all `nil` for an
/// hour it has no pressure at. Then come what follows the hour, ten numbers: the weather's pressure
/// change over the next 6, 12 and 24 hours and its lowest pressure of the next 24 less the hour's,
/// in hectopascals, then the temperature's changes over the next 6, 12 and 24 hours (degrees
/// Celsius) and the relative humidity's (percent), each `nil` when neither the history nor the
/// forecast gives it. With the conditions, the weather source's come next, four numbers
/// each: the temperature, the dew point, the apparent temperature (degrees Celsius), the relative
/// humidity, the cloud cover (percent), the wind speed and the gusts (kilometers an hour), each its
/// changes over 3, 6, 12 and 24 hours; and last the precipitation (millimeters), five numbers, the
/// hour's and its totals over 3, 6, 12 and 24 hours. A condition's numbers are all `nil` for an
/// hour it has no value at. After them comes the air, two numbers each, its level and its change
/// over 24 hours: PM2.5, PM10, ozone and nitrogen dioxide (micrograms per cubic meter), the US Air
/// Quality Index, and the alder, birch, grass, mugwort, olive and ragweed pollen (grains per cubic
/// meter). A value's numbers are both `nil` for an hour it has none at. Last comes the context: the
/// time, six numbers (the time of day's sine and cosine, the day of the week's, whether it is a
/// weekend day and whether a holiday, each 1 or 0, the holiday `nil` where the holidays aren't
/// known); the daylight, four (the day's length, sunrise and sunset in hours, and whether the sun is
/// up), all `nil` without a location, sunrise and sunset `nil` in a polar day or night; the travel,
/// three (how far the solar time shifted over 24 and over 72 hours, in hours either way, and the
/// ground's height's change over 24 hours, in meters, up positive); and the calendar, six (the hours
/// booked, the timed events and the all-day events of the hour's day, then the next day's), each
/// day's three `nil` when it wasn't read. After the context comes Health, thirty numbers, each
/// `nil` when Health holds nothing for it: the hours asleep; the heart rate variability, the resting
/// heart rate, the respiratory rate, the blood oxygen and the wrist temperature, two numbers each
/// (the level and its change over 24 hours); the steps, the minutes of exercise, the sound level,
/// the minutes in daylight, the caffeine, the alcoholic drinks and the water; whether a flow record
/// started that day (1 or 0) and the days since the period started; the mood's valence; the
/// counts of nausea, dizziness, fatigue, appetite changes and mood changes; and the medication
/// doses: those taken from a reminder over the day and the hours since the last, then those taken
/// as needed over the 30 days before the day and the hours since the last of them. Then Health's
/// detail, fifty-eight more: the main sleep's hours in bed, deep, REM and awake, its bedtime and wake
/// time against the usual in hours, and the breathing disturbances during sleep and their difference
/// from the usual; the symptoms in six groups (respiratory, digestive, cardiac, pain, hormonal,
/// other), as counts; the cycle (a positive ovulation test in the last two
/// days, 1 or 0, the cervical mucus's quality, the spotting's count, being on a contraceptive,
/// pregnant and lactating, 1 or 0, and the sexual activity's count); the diet's energy, sugar,
/// sodium, carbohydrates, protein and fat over the day and each one's difference from the usual,
/// then the hours since food; the vitals (the systolic and the diastolic blood pressure and each
/// one's difference from the usual, the blood glucose and its range over the day, the body
/// temperature, the walking heart rate, the day's highest heart rate, its high heart rate events,
/// the VO2 max, the physical effort, the minutes standing, the active energy and the body mass's
/// change over 30 days); the mind (the minutes of mindfulness, the State of Mind logs tense,
/// irritable, low, relaxed, about work and about health, and the headphones' sound level); and last
/// the day's highest UV index. After Health comes the watch's movement, four numbers: the mean
/// movement over the 24 hours before (thousandths of gravity) and the share of them the watch lay
/// still (0 through 1), both `nil` under 3 hours worn that had reached the iPhone by the hour, then
/// each one's change from the day before over the clock hours held on both, both `nil` under 3 of them.
struct FeatureVector: Hashable, Sendable {
    /// How many numbers the pressure gives: each series' level and five changes.
    static let pressureCount = 2 * seriesCount
    /// How many numbers what follows the hour gives: the pressure's three changes and its low, and
    /// the temperature's and the humidity's three changes each.
    static let forecastCount = 4 + 2 * aheadCount
    /// How many numbers the weather's other conditions give: four changes each, and the
    /// precipitation's hour and four totals.
    static let conditionsCount = 7 * changeCount + precipitationCount
    /// How many numbers the air gives: each of its eleven values' level and change.
    static let airQualityCount = 11 * airQualityValueCount
    /// How many numbers the context gives: the time's, the daylight's, the travel's and the
    /// calendar's.
    static let contextCount = timeCount + daylightCount + travelCount + 2 * dayLoadCount
    /// How many numbers Health gives: its five levels' two each, sixteen more, the doses', and its
    /// detail's.
    static let healthCount = 5 * healthLevelCount + healthOtherCount + medicationCount + healthDetailCount
    /// How many numbers the watch's movement gives: the movement, the still share, and each one's
    /// change over a day.
    static let movementCount = 4

    /// How many numbers a pressure series gives: its level and five changes.
    private static let seriesCount = 6
    /// How many numbers a quantity's changes ahead give: over 6, 12 and 24 hours.
    private static let aheadCount = 3
    /// How many numbers a condition gives: its four changes.
    private static let changeCount = 4
    /// How many numbers the precipitation gives: its hour and four totals.
    private static let precipitationCount = 5
    /// How many numbers an air quality value gives: its level and its change.
    private static let airQualityValueCount = 2
    /// How many numbers the time gives: two for the time of day, two for the day of the week, the
    /// weekend and the holiday.
    private static let timeCount = 6
    /// How many numbers the daylight gives: the day's length, sunrise, sunset, and whether the sun is
    /// up.
    private static let daylightCount = 4
    /// How many numbers the travel gives: two shifts of the solar time and one of the height.
    private static let travelCount = 3
    /// How many numbers a day of the calendar gives: the hours booked and the two counts.
    private static let dayLoadCount = 3
    /// How many numbers a Health level gives: the level and its change.
    private static let healthLevelCount = 2
    /// How many numbers Health gives beside its levels: the sleep, seven amounts over the day, the
    /// flow and the days since the period started, the mood and five symptoms.
    private static let healthOtherCount = 16
    /// How many numbers the medication doses give: a count and the hours since the last, for the
    /// doses from a reminder and for those taken as needed.
    private static let medicationCount = 4
    /// How many numbers Health's detail gives: the sleep's eight, the symptoms' six, the cycle's
    /// seven, the diet's thirteen, the vitals' fifteen, the mind's eight and the UV index.
    private static let healthDetailCount = 8 + 6 + 7 + 13 + 15 + 8 + 1

    /// The numbers, each `nil` when it is missing.
    let values: [Double?]

    /// The vector of `features`' numbers in `set`.
    init(_ features: TrainingExample.Features, set: FeatureSet) {
        let forecast = features.forecast
        let pressure = features.weather.values + (features.barometer?.values ?? Self.missing(Self.seriesCount))
            + (forecast.pressure?.values ?? Self.missing(Self.aheadCount)) + [forecast.pressureLow?.change]
            + (forecast.temperature?.values ?? Self.missing(Self.aheadCount))
            + (forecast.relativeHumidity?.values ?? Self.missing(Self.aheadCount))
        switch set {
        case .pressure:
            values = pressure
        case .pressureAndConditions:
            let conditions = features.conditions
            values = pressure
                + [
                    conditions.temperature, conditions.dewPoint, conditions.apparentTemperature, conditions.relativeHumidity,
                    conditions.cloudCover, conditions.windSpeed, conditions.windGusts
                ].flatMap { $0?.values ?? Self.missing(Self.changeCount) }
                + (conditions.precipitation?.values ?? Self.missing(Self.precipitationCount))
                + features.airQuality.values.flatMap { $0?.values ?? Self.missing(Self.airQualityValueCount) }
                + (features.time?.values ?? Self.missing(Self.timeCount))
                + (features.daylight?.values ?? Self.missing(Self.daylightCount))
                + features.travel.values
                + [features.schedule.today, features.schedule.tomorrow].flatMap { $0?.values ?? Self.missing(Self.dayLoadCount) }
                + features.health.values
                + features.movement.values
        }
    }

    /// Whether every number it has is finite.
    var isFinite: Bool {
        values.allSatisfy { $0?.isFinite ?? true }
    }

    /// `count` missing numbers.
    private static func missing(_ count: Int) -> [Double?] {
        Array(repeating: nil, count: count)
    }
}

extension TrainingExample.SeriesFeatures {
    /// The series' level and changes, in the vector's order.
    fileprivate var values: [Double?] {
        [level, rateOfChange, threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]
    }
}

extension TrainingExample.ChangesAhead {
    /// The changes ahead, in the vector's order.
    fileprivate var values: [Double?] {
        [sixHourChange, twelveHourChange, twentyFourHourChange]
    }
}

extension TrainingExample.ConditionFeatures {
    /// The condition's changes, in the vector's order.
    fileprivate var values: [Double?] {
        [threeHourChange, sixHourChange, twelveHourChange, twentyFourHourChange]
    }
}

extension TrainingExample.PrecipitationFeatures {
    /// The precipitation's hour and totals, in the vector's order.
    fileprivate var values: [Double?] {
        [lastHour, threeHourTotal, sixHourTotal, twelveHourTotal, twentyFourHourTotal]
    }
}

extension TrainingExample.AirQualityFeatures {
    /// Each value's features, in the vector's order.
    fileprivate var values: [TrainingExample.AirQualityValueFeatures?] {
        [pm25, pm10, ozone, nitrogenDioxide, usAirQualityIndex, alderPollen, birchPollen, grassPollen, mugwortPollen, olivePollen, ragweedPollen]
    }
}

extension TrainingExample.AirQualityValueFeatures {
    /// The value's level and change, in the vector's order.
    fileprivate var values: [Double?] {
        [level, twentyFourHourChange]
    }
}

extension TrainingExample.TimeFeatures {
    /// The time's numbers, in the vector's order.
    fileprivate var values: [Double?] {
        [hourSine, hourCosine, weekdaySine, weekdayCosine, isWeekend.number, isHoliday?.number]
    }
}

extension TrainingExample.DaylightFeatures {
    /// The daylight's numbers, in the vector's order.
    fileprivate var values: [Double?] {
        [dayLengthInHours, sunrise, sunset, isSunUp.number]
    }
}

extension TrainingExample.TravelFeatures {
    // The solar time's shift by its size alone: travel either way upsets the body's clock, which a
    // single weight on a signed shift would say helps one way as much as it hurts the other. The
    // height keeps its sign, as climbing is what brings on an altitude headache.
    /// The travel's numbers, in the vector's order.
    fileprivate var values: [Double?] {
        [timeZoneShiftOverDay.map(abs), timeZoneShiftOverThreeDays.map(abs), elevationChangeOverDay]
    }
}

extension TrainingExample.HealthFeatures {
    /// Health's numbers, in the vector's order.
    fileprivate var values: [Double?] {
        // Typed parts rather than one sum, which the compiler takes too long to type-check.
        let sleep: [Double?] = [sleepHours]
        let levels: [Double?] = [heartRateVariability, restingHeartRate, respiratoryRate, oxygenSaturation, wristTemperature].flatMap {
            [$0?.level, $0?.twentyFourHourChange]
        }
        let amounts: [Double?] = [steps, exerciseMinutes, environmentalAudioExposure, daylightMinutes, caffeine, alcoholicBeverages, water]
        let cycleAndMood: [Double?] = [menstrualFlowToday?.number, daysSincePeriodStarted, stateOfMindValence]
        let symptoms: [Double?] = [nausea, dizziness, fatigue, appetiteChanges, moodChanges].map { $0.map(Double.init) }
        let doses: [Double?] = [scheduledDoses.map(Double.init), hoursSinceScheduledDose, asNeededDoses.map(Double.init), hoursSinceAsNeededDose]
        let detail: [Double?] = self.sleep.values + self.symptoms.values + cycle.values + diet.values + vitals.values + mind.values + [uvIndex]
        return sleep + levels + amounts + cycleAndMood + symptoms + doses + detail
    }
}

extension TrainingExample.HealthValueFeatures? {
    /// The value and its difference from the usual, in the vector's order.
    fileprivate var values: [Double?] {
        [self?.value, self?.fromUsual]
    }
}

extension TrainingExample.HealthSleepFeatures {
    /// The sleep's numbers, in the vector's order.
    fileprivate var values: [Double?] {
        [timeInBedHours, deepSleepHours, remSleepHours, awakeHours, bedtimeFromUsual, wakeTimeFromUsual] + breathingDisturbances.values
    }
}

extension TrainingExample.HealthSymptomFeatures {
    /// The symptoms' numbers, in the vector's order.
    fileprivate var values: [Double?] {
        [respiratory, digestive, cardiac, pain, hormonal, other].map { $0.map(Double.init) }
    }
}

extension TrainingExample.HealthCycleFeatures {
    /// The cycle's numbers, in the vector's order.
    fileprivate var values: [Double?] {
        [
            ovulationTestPositive?.number, cervicalMucusQuality, intermenstrualBleeding.map(Double.init), contraceptive?.number,
            pregnant?.number, lactating?.number, sexualActivity.map(Double.init)
        ]
    }
}

extension TrainingExample.HealthDietFeatures {
    /// The diet's numbers, in the vector's order: each amount, then each difference from the usual,
    /// then the hours since food.
    fileprivate var values: [Double?] {
        let amounts = [energy, sugar, sodium, carbohydrates, protein, fat]
        return amounts.map { $0?.value } + amounts.map { $0?.fromUsual } + [hoursSinceFood]
    }
}

extension TrainingExample.HealthVitalFeatures {
    /// The vitals' numbers, in the vector's order.
    fileprivate var values: [Double?] {
        let pressure: [Double?] = systolicBloodPressure.values + diastolicBloodPressure.values
        let levels: [Double?] = [bloodGlucose, bloodGlucoseRange, bodyTemperature, walkingHeartRate, highestHeartRate]
        let activity: [Double?] = [highHeartRateEvents.map(Double.init), vo2Max, physicalEffort, standMinutes, activeEnergy, bodyMassChange]
        return pressure + levels + activity
    }
}

extension TrainingExample.HealthMindFeatures {
    /// The mind's numbers, in the vector's order.
    fileprivate var values: [Double?] {
        [mindfulMinutes] + [tense, irritable, low, relaxed, aboutWork, aboutHealth].map { $0.map(Double.init) } + [headphoneAudioExposure]
    }
}

extension TrainingExample.MovementFeatures {
    /// The movement's numbers, in the vector's order.
    fileprivate var values: [Double?] {
        [movement, stillShare, movementChange, stillShareChange]
    }
}

extension CalendarDayLoad {
    /// The day's numbers, in the vector's order.
    fileprivate var values: [Double?] {
        [bookedHours, Double(timedEvents), Double(allDayEvents)]
    }
}

extension Bool {
    /// 1 for true, 0 for false.
    fileprivate var number: Double {
        self ? 1 : 0
    }
}

import CalendarService
import Distributions
import TrainingSetModule

/// One hour's features as the regression reads them: two hundred and fifteen numbers in a fixed
/// order, each `nil` when the history doesn't have it.
///
/// The order is the weather series' pressure level and its changes over 1, 3, 6, 12 and 24 hours,
/// then the barometer's, the same six, all in hectopascals; the barometer's are all `nil` for an
/// hour it has no pressure at. Then come what follows the hour, ten numbers: the weather's pressure
/// change over the next 6, 12 and 24 hours and its lowest pressure of the next 24 less the hour's,
/// in hectopascals, then the temperature's changes over the next 6, 12 and 24 hours (degrees
/// Celsius) and the relative humidity's (percent), each `nil` when neither the history nor the
/// forecast gives it. The weather source's other conditions come next, four numbers
/// each: the temperature, the dew point, the apparent temperature (degrees Celsius), the relative
/// humidity, the cloud cover (percent), the wind speed and the gusts (kilometers an hour), each its
/// changes over 3, 6, 12 and 24 hours; and then the precipitation (millimeters), five numbers, the
/// hour's and its totals over 3, 6, 12 and 24 hours. A condition's numbers are all `nil` for an
/// hour it has no value at. After them comes the air, two numbers each, its level and its change
/// over 24 hours: PM2.5, PM10, ozone and nitrogen dioxide (micrograms per cubic meter), the US Air
/// Quality Index, and the alder, birch, grass, mugwort, olive and ragweed pollen (grains per cubic
/// meter). A value's numbers are both `nil` for an hour it has none at. Then comes the context: the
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
/// Last comes the log, twenty-seven numbers, all `nil` before the person began logging: the attacks of
/// the model's own kind, then the entries of migraine, headache, joint pain, back pain and the kinds
/// the person named, three numbers each (how many started in the last day, how many in the last 7
/// days, and how lately the latest did, 1 at the hour and halved every ``recencyHalfLifeInHours``
/// after, 0 from 7 days on), the model's own kind `nil` among the five; then how many entries of the
/// last 3 days noted poor sleep, stress, alcohol, caffeine, a skipped meal, a period, bright light, a
/// strong smell and a trigger the person named.
struct FeatureVector: Hashable, Sendable {
    /// How many numbers an hour's features give.
    static let count = FeatureGroup.columns.count

    // Halved every 6 hours: what one pain says of the next is mostly said within the first half day,
    // as a headache that turns into a migraine does within hours, and the count over 7 days carries
    // the rest. As a share that fades to 0 rather than the hours themselves, so a kind not logged
    // lately adds nothing to a prediction, neither to the risk nor to how unsure it is.
    /// How many hours after an entry the number for how lately it started halves in: 6.
    static let recencyHalfLifeInHours = 6.0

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
    /// How many numbers a day of the calendar gives: the hours booked and the two counts.
    private static let dayLoadCount = 3
    /// How many numbers a kind of pain logged gives: two counts and how lately.
    fileprivate static let loggedKindCount = 3

    /// The numbers, each `nil` when it is missing.
    let values: [Double?]

    /// The vector of `features`' numbers.
    init(_ features: TrainingExample.Features) {
        // Typed parts rather than one sum, which the compiler takes too long to type-check.
        let forecast = features.forecast
        let pressure: [Double?] = features.weather.values + (features.barometer?.values ?? Self.missing(Self.seriesCount))
        let pressureAhead: [Double?] = (forecast.pressure?.values ?? Self.missing(Self.aheadCount)) + [forecast.pressureLow?.change]
        let changesAhead: [Double?] = [forecast.temperature, forecast.relativeHumidity].flatMap { $0?.values ?? Self.missing(Self.aheadCount) }
        let conditions = features.conditions
        let conditionChanges: [Double?] = [
            conditions.temperature, conditions.dewPoint, conditions.apparentTemperature, conditions.relativeHumidity,
            conditions.cloudCover, conditions.windSpeed, conditions.windGusts
        ].flatMap { $0?.values ?? Self.missing(Self.changeCount) }
        let precipitation: [Double?] = conditions.precipitation?.values ?? Self.missing(Self.precipitationCount)
        let air: [Double?] = features.airQuality.values.flatMap { $0?.values ?? Self.missing(Self.airQualityValueCount) }
        let time: [Double?] = (features.time?.values ?? Self.missing(Self.timeCount))
            + (features.daylight?.values ?? Self.missing(Self.daylightCount))
        let calendar: [Double?] = [features.schedule.today, features.schedule.tomorrow].flatMap {
            $0?.values ?? Self.missing(Self.dayLoadCount)
        }
        let weather: [Double?] = pressure + pressureAhead + changesAhead + conditionChanges + precipitation + air
        let context: [Double?] = time + features.travel.values + calendar
        let body: [Double?] = features.health.values + features.movement.values
        let logged: [Double?] = features.log.values
        values = weather + context + body + logged
    }

    /// Whether every number it has is finite.
    var isFinite: Bool {
        values.allSatisfy { $0?.isFinite ?? true }
    }

    /// `count` missing numbers.
    fileprivate static func missing(_ count: Int) -> [Double?] {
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

extension TrainingExample.LogFeatures {
    /// The log's numbers, in the vector's order.
    fileprivate var values: [Double?] {
        let others: [TrainingExample.PainKindFeatures?] = [kinds[.migraine], kinds[.headache], kinds[.jointPain], kinds[.backPain], kinds[.other]]
        let kindValues: [Double?] = ([own] + others).flatMap { $0?.values ?? FeatureVector.missing(FeatureVector.loggedKindCount) }
        let noted: [PainLog.Trigger] = [
            .poorSleep, .stress, .alcohol, .caffeine, .skippedMeal, .period, .brightLight, .strongSmell, .other
        ]
        return kindValues + noted.map { trigger in triggers.map { Double($0[trigger] ?? 0) } }
    }
}

extension TrainingExample.PainKindFeatures {
    /// The kind's numbers, in the vector's order.
    fileprivate var values: [Double?] {
        // fdlibm's exponential, so the number is the same bits on every platform.
        let halvings = hoursSinceLatest / FeatureVector.recencyHalfLifeInHours
        let isPastWeek = hoursSinceLatest >= TrainingExample.LogFeatures.weekInHours
        return [Double(lastDay), Double(lastWeek), isPastWeek ? 0 : Fdlibm.exp(-halvings * Fdlibm.log(2))]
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

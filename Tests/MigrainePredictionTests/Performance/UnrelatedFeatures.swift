import CalendarService
import Foundation
import Generators
import Sampling
import TrainingSetModule

// Without these the back-test would prove little: a feature every hour misses is left out of the fit,
// and what the priors of the many sources are for is to keep a hundred and fifty of them, none of
// which has anything to do with the pain, from passing off chance as a pattern after a few attacks.
/// Everything else an app could know of a ``SyntheticPerson``: the weather's other
/// conditions, the air, the daylight, the travel, the calendar, the whole of Health and the watch's
/// movement. All of it varies as such things do, by the hour or by the day, each value near the one
/// before it and missing for a stretch now and then, and none of it follows the pain or the weather.
struct UnrelatedFeatures {
    /// Numbers of about unit spread around 0, each a value an hour, `nil` where it is missing.
    private let hourly: [[Double?]]
    /// The same, a value a day, from a day before the first through a day past the last.
    private let daily: [[Double?]]

    /// The features of `hours` hours, drawn from `seed` in a stream apart from the weather's and the
    /// pain's.
    init(seed: UInt64, hours: Int) {
        var generator = Xoshiro256StarStar(seed: seed &+ 2_000_000)
        /// `count` numbers, each `persistence` of the one before it and a draw, of a deviation of 1 in
        /// the long run, missing from one drawn with `leaves` until one drawn with `returns`.
        func series(_ count: Int, persistence: Double, leaves: Double, returns: Double) -> [Double?] {
            let step = (3 * (1 - persistence * persistence)).squareRoot()
            var value = generator.uniform(in: -1.7 ..< 1.7)
            var isMissing = false
            return (0 ..< count).map { _ in
                value = persistence * value + generator.uniform(in: -step ..< step)
                isMissing = generator.bernoulli(isMissing ? 1 - returns : leaves)
                return isMissing ? nil : value
            }
        }
        // A day of hours to find its way back to 0, and a stretch of 10 hours missing in 200.
        hourly = (0 ..< Hour.columns).map { _ in series(hours, persistence: 0.96, leaves: 0.005, returns: 0.1) }
        // Two days or so, and two days missing in every 25.
        daily = (0 ..< Day.columns).map { _ in series(hours / 24 + 3, persistence: 0.6, leaves: 0.04, returns: 0.5) }
    }

    /// `known`, the features of the weather, the time and the log at `hour`, counted from the first,
    /// with everything else beside them.
    func features(beside known: TrainingExample.Features, at hour: Int) -> TrainingExample.Features {
        var hours = Hour(hour: hour, columns: hourly)
        var today = Day(index: hour / 24 + 1, columns: daily)
        let conditions = TrainingExample.WeatherConditionsFeatures(
            temperature: known.conditions.temperature,
            dewPoint: hours.condition(4),
            apparentTemperature: hours.condition(6),
            relativeHumidity: known.conditions.relativeHumidity,
            cloudCover: hours.condition(30),
            windSpeed: hours.condition(8),
            windGusts: hours.condition(12),
            precipitation: hours.precipitation()
        )
        let airQuality = TrainingExample.AirQualityFeatures(
            pm25: hours.air(10), pm10: hours.air(20), ozone: hours.air(60), nitrogenDioxide: hours.air(15), usAirQualityIndex: hours.air(40),
            alderPollen: hours.air(10), birchPollen: hours.air(10), grassPollen: hours.air(10), mugwortPollen: hours.air(10),
            olivePollen: hours.air(10), ragweedPollen: hours.air(10)
        )
        let movement = TrainingExample.MovementFeatures(
            movement: hours.amount(30), stillShare: hours.amount(0.3), movementChange: hours.level(0, 10), stillShareChange: hours.level(0, 0.1)
        )
        let daylight = today.level(12, 1).map { length in
            TrainingExample.DaylightFeatures(
                dayLengthInHours: length, sunrise: 12 - length / 2, sunset: 12 + length / 2, isSunUp: abs(Double(hour % 24) - 12) < length / 2
            )
        }
        let travel = TrainingExample.TravelFeatures(
            timeZoneShiftOverDay: today.rarely(3), timeZoneShiftOverThreeDays: today.rarely(3), elevationChangeOverDay: today.rarely(900)
        )
        let schedule = today.schedule()
        let health = today.health()
        return TrainingExample.Features(
            weather: known.weather, barometer: known.barometer, conditions: conditions, forecast: known.forecast, airQuality: airQuality,
            time: known.time, daylight: daylight, travel: travel, schedule: schedule, health: health, movement: movement, log: known.log
        )
    }
}

// Each number read takes the next column, in the order the features are read above and below, the
// same at every hour.
/// The numbers of one hour, each read from a column of its own.
private struct Hour {
    /// How many columns the features read.
    static let columns = 21

    let hour: Int
    let columns: [[Double?]]
    var next = 0

    private mutating func column() -> [Double?] {
        defer { next += 1 }
        return columns[next]
    }

    private func value(_ column: [Double?], hoursBefore: Int) -> Double? {
        hour >= hoursBefore ? column[hour - hoursBefore] : nil
    }

    /// A number around `middle`, of a deviation of `spread`.
    mutating func level(_ middle: Double, _ spread: Double) -> Double? {
        column()[hour].map { middle + spread * $0 }
    }

    /// A number above 0, of `middle` or so.
    mutating func amount(_ middle: Double) -> Double? {
        level(middle, middle / 3).map { max(0, $0) }
    }

    /// How a condition of a deviation of `spread` changed.
    mutating func condition(_ spread: Double) -> TrainingExample.ConditionFeatures? {
        let column = column()
        guard let now = column[hour] else { return nil }
        func change(over hours: Int) -> Double? { value(column, hoursBefore: hours).map { spread * (now - $0) } }
        return TrainingExample.ConditionFeatures(
            threeHourChange: change(over: 3), sixHourChange: change(over: 6),
            twelveHourChange: change(over: 12), twentyFourHourChange: change(over: 24)
        )
    }

    /// What falls: nothing most hours.
    mutating func precipitation() -> TrainingExample.PrecipitationFeatures? {
        let column = column()
        guard let now = column[hour] else { return nil }
        func total(_ hours: Int) -> Double { (0 ..< hours).compactMap { value(column, hoursBefore: $0) }.reduce(0) { $0 + max(0, $1 - 1) } }
        return TrainingExample.PrecipitationFeatures(
            lastHour: max(0, now - 1), threeHourTotal: total(3), sixHourTotal: total(6), twelveHourTotal: total(12), twentyFourHourTotal: total(24)
        )
    }

    /// An air quality value above 0, of `middle` or so, and its change over the day.
    mutating func air(_ middle: Double) -> TrainingExample.AirQualityValueFeatures? {
        let column = column()
        func level(_ value: Double) -> Double { max(0, middle + middle / 3 * value) }
        guard let now = column[hour].map(level) else { return nil }
        return TrainingExample.AirQualityValueFeatures(level: now, twentyFourHourChange: value(column, hoursBefore: 24).map { now - level($0) })
    }
}

/// The numbers of one day, each read from a column of its own.
private struct Day {
    /// How many columns the features read.
    static let columns = 81

    let index: Int
    let columns: [[Double?]]
    var next = 0

    private mutating func column() -> [Double?] {
        defer { next += 1 }
        return columns[next]
    }

    /// A number around `middle`, of a deviation of `spread`.
    mutating func level(_ middle: Double, _ spread: Double) -> Double? {
        column()[index].map { middle + spread * $0 }
    }

    /// A number above 0, of `middle` or so.
    mutating func amount(_ middle: Double) -> Double? {
        level(middle, middle / 3).map { max(0, $0) }
    }

    /// `size` one day in twenty or so, 0 on any other.
    mutating func rarely(_ size: Double) -> Double? {
        column()[index].map { $0 > 1.6 ? size : 0 }
    }

    /// Whether something happened, as it does one day in six or so.
    mutating func flag() -> Bool? {
        column()[index].map { $0 > 1 }
    }

    /// How often something happened: 0 most days, now and then 1 or 2.
    mutating func count() -> Int? {
        column()[index].map { max(0, Int($0.rounded())) }
    }

    /// A level of `middle` or so, and its change from the day before.
    mutating func levelAndChange(_ middle: Double) -> TrainingExample.HealthLevelFeatures? {
        let column = column()
        return column[index].map { now in
            TrainingExample.HealthLevelFeatures(
                level: middle + middle / 10 * now,
                twentyFourHourChange: column[index - 1].map { middle / 10 * (now - $0) }
            )
        }
    }

    /// A value of `middle` or so, and how far it is from the usual.
    mutating func valueAndUsual(_ middle: Double) -> TrainingExample.HealthValueFeatures? {
        level(0, middle / 4).map { TrainingExample.HealthValueFeatures(value: middle + $0, fromUsual: $0) }
    }

    /// What the calendar holds on this day and the next.
    mutating func schedule() -> TrainingExample.ScheduleFeatures {
        let hours = column(), timed = column(), allDay = column()
        func load(_ day: Int) -> CalendarDayLoad? {
            guard let booked = hours[day], let events = timed[day], let whole = allDay[day] else { return nil }
            return CalendarDayLoad(
                bookedHours: max(0, 3 + 2 * booked),
                timedEvents: max(0, Int((3 + events).rounded())),
                allDayEvents: whole > 1 ? 1 : 0
            )
        }
        return TrainingExample.ScheduleFeatures(today: load(index), tomorrow: load(index + 1))
    }

    /// Everything Health may say of the day.
    mutating func health() -> TrainingExample.HealthFeatures {
        let sleep = TrainingExample.HealthSleepFeatures(
            timeInBedHours: amount(8), deepSleepHours: amount(1), remSleepHours: amount(2), awakeHours: amount(0.5),
            bedtimeFromUsual: level(0, 1), wakeTimeFromUsual: level(0, 1), breathingDisturbances: valueAndUsual(5)
        )
        let symptoms = TrainingExample.HealthSymptomFeatures(
            respiratory: count(), digestive: count(), cardiac: count(), pain: count(), hormonal: count(), other: count()
        )
        let cycle = TrainingExample.HealthCycleFeatures(
            ovulationTestPositive: flag(), cervicalMucusQuality: amount(3), intermenstrualBleeding: count(), contraceptive: flag(),
            pregnant: flag(), lactating: flag(), sexualActivity: count()
        )
        let diet = TrainingExample.HealthDietFeatures(
            energy: valueAndUsual(2_000), sugar: valueAndUsual(60), sodium: valueAndUsual(2_000), carbohydrates: valueAndUsual(250),
            protein: valueAndUsual(80), fat: valueAndUsual(70), hoursSinceFood: amount(6)
        )
        let vitals = TrainingExample.HealthVitalFeatures(
            systolicBloodPressure: valueAndUsual(120), diastolicBloodPressure: valueAndUsual(80),
            bloodGlucose: amount(100), bloodGlucoseRange: amount(40),
            bodyTemperature: level(36.6, 0.3), walkingHeartRate: level(90, 8), highestHeartRate: level(130, 15), highHeartRateEvents: count(),
            vo2Max: level(40, 2), physicalEffort: amount(4), standMinutes: amount(90), activeEnergy: amount(500), bodyMassChange: level(0, 1)
        )
        let mind = TrainingExample.HealthMindFeatures(
            mindfulMinutes: amount(10), tense: count(), irritable: count(), low: count(), relaxed: count(), aboutWork: count(), aboutHealth: count(),
            headphoneAudioExposure: amount(60)
        )
        return TrainingExample.HealthFeatures(
            sleepHours: amount(7), heartRateVariability: levelAndChange(50), restingHeartRate: levelAndChange(60),
            respiratoryRate: levelAndChange(15),
            oxygenSaturation: levelAndChange(96), wristTemperature: levelAndChange(36), steps: amount(7_000), exerciseMinutes: amount(30),
            environmentalAudioExposure: amount(65), daylightMinutes: amount(60), caffeine: amount(200),
            alcoholicBeverages: rarely(2), water: amount(2),
            menstrualFlowToday: flag(), daysSincePeriodStarted: amount(14), stateOfMindValence: level(0, 0.3),
            nausea: count(), dizziness: count(), fatigue: count(), appetiteChanges: count(), moodChanges: count(),
            scheduledDoses: count(), hoursSinceScheduledDose: amount(12), asNeededDoses: count(), hoursSinceAsNeededDose: amount(300),
            sleep: sleep, symptoms: symptoms, cycle: cycle, diet: diet, vitals: vitals, mind: mind, uvIndex: amount(5)
        )
    }
}

// How long fitting a kind's model takes, in an optimized build: the service fits each kind's model
// to up to a year of hours, again whenever the hour moves, and Newton's steps over every
// feature (some 400 columns) are the heaviest work the risk does.
//
// Only public API, and no mocks, so the test builds and runs under --config=release. The features
// are drawn from a SwiftPRNG generator through its platform-stable draws, so every run fits the
// same history.

import CalendarService
import Foundation
import Generators
import MigrainePrediction
import Sampling
import Testing
import TrainingSetModule

// The debug bound on the fit (90 s, below) needs more than the release build's minute; Swift
// Testing's minute granularity leaves room for drawing the year of examples too.
#if DEBUG
private let suiteTimeLimit = TimeLimitTrait.Duration.minutes(3)
#else
private let suiteTimeLimit = TimeLimitTrait.Duration.minutes(1)
#endif

extension OptimizedPredictionTests {
    @Suite("MigrainePrediction: performance", .timeLimit(suiteTimeLimit))
    struct MigrainePredictionPerformanceTests {
        // A year of hours with 40 migraines, every feature drawn at every hour but the share each source
        // misses, so every column varies, and Newton's steps solve the whole width.
        @Test func aYearOfHoursWithEveryFeatureVaryingFitsInUnderFiveSeconds() throws {
            var generator = Xoshiro256StarStar(seed: 89)
            let hours = 365 * 24
            let starts = Set((0 ..< 40).map { 200 + $0 * 213 })
            func change(_ spread: Double) -> Double { generator.uniform(in: -spread ..< spread) }
            func condition(_ spread: Double) -> TrainingExample.ConditionFeatures {
                TrainingExample.ConditionFeatures(
                    threeHourChange: change(spread),
                    sixHourChange: change(spread),
                    twelveHourChange: change(spread),
                    twentyFourHourChange: change(spread)
                )
            }
            func ahead(_ spread: Double) -> TrainingExample.ChangesAhead {
                TrainingExample.ChangesAhead(sixHourChange: change(spread), twelveHourChange: change(spread), twentyFourHourChange: change(spread))
            }
            func air(_ top: Double) -> TrainingExample.AirQualityValueFeatures {
                TrainingExample.AirQualityValueFeatures(level: generator.uniform(in: 0 ..< top), twentyFourHourChange: change(top / 4))
            }
            func amount(_ top: Double) -> Double { generator.uniform(in: 0 ..< top) }
            func count() -> Int { generator.integer(in: 0 ... 3) }
            func logged() -> TrainingExample.PainKindFeatures {
                TrainingExample.PainKindFeatures(lastDay: count(), lastWeek: count(), hoursSinceLatest: amount(168))
            }
            func level(_ middle: Double) -> TrainingExample.HealthLevelFeatures {
                TrainingExample.HealthLevelFeatures(level: middle + change(middle / 10), twentyFourHourChange: change(middle / 10))
            }
            func value(_ middle: Double) -> TrainingExample.HealthValueFeatures {
                TrainingExample.HealthValueFeatures(value: middle + change(middle / 4), fromUsual: change(middle / 4))
            }
            func health() -> TrainingExample.HealthFeatures {
                TrainingExample.HealthFeatures(
                    sleepHours: amount(9), heartRateVariability: level(50), restingHeartRate: level(60), respiratoryRate: level(15),
                    oxygenSaturation: level(96), wristTemperature: level(36), steps: amount(12_000), exerciseMinutes: amount(60),
                    environmentalAudioExposure: amount(80), daylightMinutes: amount(120), caffeine: amount(400), alcoholicBeverages: amount(3),
                    water: amount(3), menstrualFlowToday: generator.bernoulli(0.2), daysSincePeriodStarted: amount(28), stateOfMindValence: change(1),
                    nausea: count(), dizziness: count(), fatigue: count(), appetiteChanges: count(), moodChanges: count(),
                    scheduledDoses: count(), hoursSinceScheduledDose: amount(72), asNeededDoses: count(), hoursSinceAsNeededDose: amount(720),
                    sleep: TrainingExample.HealthSleepFeatures(
                        timeInBedHours: amount(10), deepSleepHours: amount(2), remSleepHours: amount(3), awakeHours: amount(2),
                        bedtimeFromUsual: change(3), wakeTimeFromUsual: change(3), breathingDisturbances: value(5)
                    ),
                    symptoms: TrainingExample.HealthSymptomFeatures(
                        respiratory: count(), digestive: count(), cardiac: count(), pain: count(), hormonal: count(), other: count()
                    ),
                    cycle: TrainingExample.HealthCycleFeatures(
                        ovulationTestPositive: generator.bernoulli(0.1), cervicalMucusQuality: amount(5), intermenstrualBleeding: count(),
                        contraceptive: generator.bernoulli(0.5), pregnant: generator.bernoulli(0.1), lactating: generator.bernoulli(0.1),
                        sexualActivity: count()
                    ),
                    diet: TrainingExample.HealthDietFeatures(
                        energy: value(2_000), sugar: value(60), sodium: value(2_000), carbohydrates: value(250), protein: value(80), fat: value(70),
                        hoursSinceFood: amount(20)
                    ),
                    vitals: TrainingExample.HealthVitalFeatures(
                        systolicBloodPressure: value(120), diastolicBloodPressure: value(80),
                        bloodGlucose: amount(150), bloodGlucoseRange: amount(80),
                        bodyTemperature: 36.6 + change(1), walkingHeartRate: 90 + change(20), highestHeartRate: 130 + change(40),
                        highHeartRateEvents: count(), vo2Max: 40 + change(5), physicalEffort: amount(8), standMinutes: amount(120),
                        activeEnergy: amount(900), bodyMassChange: change(3)
                    ),
                    mind: TrainingExample.HealthMindFeatures(
                        mindfulMinutes: amount(20), tense: count(), irritable: count(), low: count(), relaxed: count(), aboutWork: count(),
                        aboutHealth: count(), headphoneAudioExposure: amount(90)
                    ),
                    uvIndex: amount(10)
                )
            }
            let examples = (0 ..< hours).map { (hour: Int) -> TrainingExample in
                let weather = TrainingExample.SeriesFeatures(
                    level: 1_013 + change(15),
                    rateOfChange: change(1),
                    threeHourChange: change(4),
                    sixHourChange: change(6),
                    twelveHourChange: change(9),
                    twentyFourHourChange: change(12)
                )
                let barometer = hour % 4 == 0 ? nil : TrainingExample.SeriesFeatures(
                    level: 1_000 + change(15),
                    rateOfChange: change(1),
                    threeHourChange: change(4),
                    sixHourChange: change(6),
                    twelveHourChange: change(9),
                    twentyFourHourChange: change(12)
                )
                let conditions = TrainingExample.WeatherConditionsFeatures(
                    temperature: condition(8),
                    dewPoint: condition(8),
                    apparentTemperature: condition(10),
                    relativeHumidity: condition(30),
                    cloudCover: condition(50),
                    windSpeed: condition(20),
                    windGusts: condition(30)
                )
                let forecast = TrainingExample.ForecastFeatures(
                    pressure: ahead(12),
                    pressureLow: TrainingExample.LowAhead(change: -abs(change(12)), hoursToLow: generator.integer(in: 0 ... 23)),
                    temperature: ahead(8),
                    relativeHumidity: ahead(30)
                )
                let airQuality = TrainingExample.AirQualityFeatures(
                    pm25: air(50),
                    pm10: air(80),
                    ozone: air(200),
                    nitrogenDioxide: air(60),
                    usAirQualityIndex: air(150),
                    alderPollen: air(70),
                    birchPollen: air(70),
                    grassPollen: air(70),
                    mugwortPollen: air(70),
                    olivePollen: air(70),
                    ragweedPollen: air(70)
                )
                let angle = Double(hour % 24) / 24 * 2 * Double.pi
                let weekday = Double(hour / 24 % 7) / 7 * 2 * Double.pi
                let time = TrainingExample.TimeFeatures(
                    hourSine: sin(angle),
                    hourCosine: cos(angle),
                    weekdaySine: sin(weekday),
                    weekdayCosine: cos(weekday),
                    isWeekend: hour / 24 % 7 >= 5,
                    isHoliday: hour % 11 == 0 ? nil : hour / 24 % 30 == 0
                )
                let daylight = hour % 13 == 0 ? nil : TrainingExample.DaylightFeatures(
                    dayLengthInHours: 12 + change(3), sunrise: 6 + change(1), sunset: 18 + change(1), isSunUp: hour % 24 > 6
                )
                let travel = hour % 17 == 0 ? TrainingExample.TravelFeatures() : TrainingExample.TravelFeatures(
                    timeZoneShiftOverDay: change(3), timeZoneShiftOverThreeDays: change(3), elevationChangeOverDay: change(900)
                )
                func load() -> CalendarDayLoad? {
                    hour % 19 == 0 ? nil : CalendarDayLoad(
                        bookedHours: generator.uniform(in: 0 ..< 8),
                        timedEvents: generator.integer(in: 0 ... 6),
                        allDayEvents: generator.integer(in: 0 ... 2)
                    )
                }
                let schedule = TrainingExample.ScheduleFeatures(today: load(), tomorrow: load())
                let movement = hour % 23 == 0 ? TrainingExample.MovementFeatures() : TrainingExample.MovementFeatures(
                    movement: 30 + change(20), stillShare: generator.uniform(in: 0 ..< 1), movementChange: change(20), stillShareChange: change(0.5)
                )
                return TrainingExample(
                    hour: Date(timeIntervalSince1970: Double(hour) * 3_600),
                    features: TrainingExample.Features(
                        weather: weather,
                        barometer: barometer,
                        conditions: conditions,
                        forecast: forecast,
                        airQuality: airQuality,
                        time: time,
                        daylight: daylight,
                        travel: travel,
                        schedule: schedule,
                        health: hour % 7 == 0 ? TrainingExample.HealthFeatures() : health(),
                        movement: movement,
                        log: TrainingExample.LogFeatures(
                            own: logged(),
                            kinds: Dictionary(uniqueKeysWithValues: PainLog.Kind.allCases.map { ($0, logged()) }),
                            triggers: Dictionary(uniqueKeysWithValues: PainLog.Trigger.allCases.map { ($0, count()) })
                        )
                    ),
                    label: starts.contains { $0 > hour && $0 <= hour + 24 },
                    weight: generator.uniform(in: 0.25 ..< 2)
                )
            }
            // The Newton steps are dense linear algebra, which a debug build runs about twenty times slower
            // (some 20 s), so `just test` checks only that the fit doesn't blow up (over 4 times that) and
            // `just test-release` holds it to 5 s.
            #if DEBUG
            let limit = Duration.seconds(90)
            #else
            let limit = Duration.seconds(5)
            #endif
            let probabilities = 0.0 ... 1.0

            let clock = ContinuousClock()
            let began = clock.now
            let actual = MigrainePredictor(examples: examples, migrainesLogged: starts.count, loggingStart: .distantPast)
            let took = clock.now - began

            guard case .bayesianLogisticRegression(let model) = actual else {
                Issue.record("Expected a fitted model, got \(actual)")
                return
            }
            let risk = model.risk(of: examples[examples.count - 1].features, migrainesLogged: starts.count)
            #expect(probabilities.contains(risk.probability))
            #expect(took < limit, "took \(took)")
        }
    }
}

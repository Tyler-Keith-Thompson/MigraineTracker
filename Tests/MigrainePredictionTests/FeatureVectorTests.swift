import CalendarService
import Foundation
import Testing
import TrainingSetModule
@testable import MigrainePrediction

@Suite
struct FeatureVectorTests {
    // What follows the hour sits after the barometer's six, in both sets: the pressure's changes
    // over the next 6, 12 and 24 hours and its low less the hour's, then the temperature's three and
    // the humidity's; a quantity the forecast doesn't give is three missing numbers.
    @Test func whatFollowsTheHourTakesTheTenColumnsAfterTheBarometerInEverySet() {
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil,
            forecast: .init(
                pressure: .init(sixHourChange: -2, twelveHourChange: -4.5, twentyFourHourChange: nil),
                pressureLow: .init(change: -6, hoursToLow: 18),
                temperature: nil,
                relativeHumidity: .init(sixHourChange: 10, twelveHourChange: 15, twentyFourHourChange: 20)
            )
        )
        let expected: [Double?] = [1_000] + [Double?](repeating: nil, count: 11) + [-2, -4.5, nil, -6] + [nil, nil, nil] + [10, 15, 20]

        let actualPressure = FeatureVector(features, set: .pressure).values
        let actualWithConditions = Array(FeatureVector(features, set: .pressureAndConditions).values.prefix(22))

        #expect(actualPressure == expected)
        #expect(actualWithConditions == expected)
    }

    @Test func eachSetGivesTheNumbersItsCountSays() {
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil
        )
        let expected = [22, 188]

        let actual = [FeatureSet.pressure, .pressureAndConditions].map { FeatureVector(features, set: $0).values.count }

        #expect(actual == expected)
        #expect([FeatureSet.pressure.count, FeatureSet.pressureAndConditions.count] == expected)
    }

    // Each condition's four changes sit where the vector's order puts them, after the twenty-two of the
    // pressure and what follows it, in degrees Celsius, percent and kilometers an hour as given, and the precipitation's
    // five last; the pressure alone leaves them all out.
    @Test func eachConditionTakesItsOwnColumnsAfterThePressure() {
        func condition(_ base: Double) -> TrainingExample.ConditionFeatures {
            TrainingExample.ConditionFeatures(
                threeHourChange: base,
                sixHourChange: base + 0.25,
                twelveHourChange: base + 0.5,
                twentyFourHourChange: nil
            )
        }
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil,
            conditions: .init(
                temperature: condition(10),
                dewPoint: condition(20),
                apparentTemperature: nil,
                relativeHumidity: condition(40),
                cloudCover: condition(50),
                windSpeed: condition(60),
                windGusts: condition(70),
                precipitation: .init(lastHour: 1, threeHourTotal: 2, sixHourTotal: nil, twelveHourTotal: 4, twentyFourHourTotal: 5)
            )
        )
        func four(_ base: Double) -> [Double?] {
            [base, base + 0.25, base + 0.5, nil]
        }
        let pressure: [Double?] = [1_000] + [Double?](repeating: nil, count: 21)
        let missing = [Double?](repeating: nil, count: 4)
        let expectedWithConditions: [Double?] = pressure + four(10) + four(20) + missing + four(40) + four(50) + four(60) + four(70)
            + [1, 2, nil, 4, 5] + [Double?](repeating: nil, count: 22 + 19 + 88 + 4)
        let expectedPressure = pressure

        let actualWithConditions = FeatureVector(features, set: .pressureAndConditions).values
        let actualPressure = FeatureVector(features, set: .pressure).values

        #expect(actualWithConditions == expectedWithConditions)
        #expect(actualPressure == expectedPressure)
    }

    // Each air quality value's level and change sit where the vector's order puts them, after the
    // conditions' 33, in the order the features name them; the pressure alone leaves them all out.
    @Test func eachAirQualityValueTakesItsOwnTwoColumnsAfterTheConditions() {
        func value(_ base: Double) -> TrainingExample.AirQualityValueFeatures {
            TrainingExample.AirQualityValueFeatures(level: base, twentyFourHourChange: base + 0.5)
        }
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil,
            airQuality: .init(
                pm25: value(1),
                pm10: value(2),
                ozone: value(3),
                nitrogenDioxide: value(4),
                usAirQualityIndex: value(5),
                alderPollen: nil,
                birchPollen: value(7),
                grassPollen: value(8),
                mugwortPollen: value(9),
                olivePollen: value(10),
                ragweedPollen: TrainingExample.AirQualityValueFeatures(level: 11, twentyFourHourChange: nil)
            )
        )
        func two(_ base: Double) -> [Double?] {
            [base, base + 0.5]
        }
        let pressure: [Double?] = [1_000] + [Double?](repeating: nil, count: 21)
        let conditions = [Double?](repeating: nil, count: 33)
        let expectedWithConditions: [Double?] = pressure + conditions + two(1) + two(2) + two(3) + two(4) + two(5) + [nil, nil]
            + two(7) + two(8) + two(9) + two(10) + [11, nil] + [Double?](repeating: nil, count: 19 + 88 + 4)
        let expectedPressure = pressure

        let actualWithConditions = FeatureVector(features, set: .pressureAndConditions).values
        let actualPressure = FeatureVector(features, set: .pressure).values

        #expect(actualWithConditions == expectedWithConditions)
        #expect(actualPressure == expectedPressure)
    }

    // The context's nineteen numbers sit after the air's 22 and before Health's 88 and the movement's 4: the time (a Saturday at 06:00,
    // not a holiday), the daylight (a polar day: no sunrise or sunset), the travel (a shift of 5
    // hours west in a day, 9 east in three, by their size; 600 m down in a day) and the calendar (the
    // day's load, the next day's missing); the pressure alone leaves them all out.
    @Test func theContextTakesTheNineteenColumnsAfterTheAirAndTheShiftsTheirSize() {
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil,
            time: TrainingExample.TimeFeatures(hourSine: 1, hourCosine: 0, weekdaySine: -0.75, weekdayCosine: 0.5, isWeekend: true, isHoliday: false),
            daylight: TrainingExample.DaylightFeatures(dayLengthInHours: 24, sunrise: nil, sunset: nil, isSunUp: true),
            travel: TrainingExample.TravelFeatures(timeZoneShiftOverDay: -5, timeZoneShiftOverThreeDays: 9, elevationChangeOverDay: -600),
            schedule: TrainingExample.ScheduleFeatures(today: CalendarDayLoad(bookedHours: 3.5, timedEvents: 4, allDayEvents: 1))
        )
        let pressure: [Double?] = [1_000] + [Double?](repeating: nil, count: 21)
        let weatherAndAir = [Double?](repeating: nil, count: 33 + 22)
        let expectedWithConditions: [Double?] = pressure + weatherAndAir + [1, 0, -0.75, 0.5, 1, 0] + [24, nil, nil, 1] + [5, 9, -600]
            + [3.5, 4, 1] + [nil, nil, nil] + [Double?](repeating: nil, count: 88 + 4)
        let expectedPressure = pressure

        let actualWithConditions = FeatureVector(features, set: .pressureAndConditions).values
        let actualPressure = FeatureVector(features, set: .pressure).values

        #expect(actualWithConditions == expectedWithConditions)
        #expect(actualPressure == expectedPressure)
    }

    // Health's first thirty numbers sit after the context's 19: the hours asleep; the heart rate
    // variability, the resting heart rate, the respiratory rate, the blood oxygen and the wrist
    // temperature, each its level and change; the seven amounts of the day; the flow (1 or 0) and the
    // days since the period started; the mood; the five symptoms' counts; and the doses, from a
    // reminder and as needed, each a count and the hours since the last. The detail's 58 and the movement's 4
    // follow, missing here. The pressure alone leaves them all out.
    @Test func healthTakesThirtyColumnsAfterTheContextInItsOrder() {
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil,
            health: TrainingExample.HealthFeatures(
                sleepHours: 6.5,
                heartRateVariability: TrainingExample.HealthLevelFeatures(level: 42, twentyFourHourChange: -3),
                restingHeartRate: nil,
                respiratoryRate: TrainingExample.HealthLevelFeatures(level: 14, twentyFourHourChange: nil),
                oxygenSaturation: TrainingExample.HealthLevelFeatures(level: 97, twentyFourHourChange: 1),
                wristTemperature: TrainingExample.HealthLevelFeatures(level: 35.5, twentyFourHourChange: 0.25),
                steps: 8_000,
                exerciseMinutes: 30,
                environmentalAudioExposure: 65,
                daylightMinutes: nil,
                caffeine: 190,
                alcoholicBeverages: 2,
                water: 1_500,
                menstrualFlowToday: false,
                daysSincePeriodStarted: 12.5,
                stateOfMindValence: -0.5,
                nausea: 1,
                dizziness: nil,
                fatigue: 2,
                appetiteChanges: nil,
                moodChanges: 3,
                scheduledDoses: 2,
                hoursSinceScheduledDose: 4.5,
                asNeededDoses: nil,
                hoursSinceAsNeededDose: 30
            )
        )
        let pressure: [Double?] = [1_000] + [Double?](repeating: nil, count: 21)
        let beforeHealth = [Double?](repeating: nil, count: 33 + 22 + 6 + 4)
        let travel: [Double?] = [nil, nil, nil]
        let calendar = [Double?](repeating: nil, count: 6)
        let health: [Double?] = [6.5, 42, -3, nil, nil, 14, nil, 97, 1, 35.5, 0.25]
            + [8_000, 30, 65, nil, 190, 2, 1_500]
            + [0, 12.5, -0.5]
            + [1, nil, 2, nil, 3]
            + [2, 4.5, nil, 30]
            + [Double?](repeating: nil, count: 58 + 4)
        let expectedWithConditions = pressure + beforeHealth + travel + calendar + health
        let expectedPressure = pressure

        let actualWithConditions = FeatureVector(features, set: .pressureAndConditions).values
        let actualPressure = FeatureVector(features, set: .pressure).values

        #expect(actualWithConditions == expectedWithConditions)
        #expect(actualPressure == expectedPressure)
    }

    // Health's detail takes fifty-eight columns, before the movement's four: the sleep's eight (in bed, deep, REM, awake,
    // bedtime and wake time against the usual, the breathing disturbances and their difference from
    // the usual), the symptoms' six, the cycle's seven (true as 1, false as 0), the diet's six
    // amounts, then their six differences from the usual, then the hours since food, the vitals'
    // fifteen, the mind's eight and the UV index. The pressure alone leaves them all out.
    @Test func healthsDetailTakesFiftyEightColumnsAfterTheRestOfHealthInItsOrder() {
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil,
            health: TrainingExample.HealthFeatures(
                sleep: TrainingExample.HealthSleepFeatures(
                    timeInBedHours: 8,
                    deepSleepHours: 1.25,
                    remSleepHours: 1.5,
                    awakeHours: 0.5,
                    bedtimeFromUsual: 1.5,
                    wakeTimeFromUsual: -0.75,
                    breathingDisturbances: TrainingExample.HealthValueFeatures(value: 6, fromUsual: 2)
                ),
                symptoms: TrainingExample.HealthSymptomFeatures(
                    respiratory: 2,
                    digestive: nil,
                    cardiac: 1,
                    pain: 3,
                    hormonal: nil,
                    other: 1
                ),
                cycle: TrainingExample.HealthCycleFeatures(
                    ovulationTestPositive: true,
                    cervicalMucusQuality: 5,
                    intermenstrualBleeding: nil,
                    contraceptive: false,
                    pregnant: nil,
                    lactating: nil,
                    sexualActivity: 1
                ),
                diet: TrainingExample.HealthDietFeatures(
                    energy: TrainingExample.HealthValueFeatures(value: 1_800, fromUsual: -400),
                    sugar: TrainingExample.HealthValueFeatures(value: 60, fromUsual: nil),
                    sodium: nil,
                    carbohydrates: TrainingExample.HealthValueFeatures(value: 220, fromUsual: 20),
                    protein: TrainingExample.HealthValueFeatures(value: 70, fromUsual: -5),
                    fat: TrainingExample.HealthValueFeatures(value: 65, fromUsual: 10),
                    hoursSinceFood: 7
                ),
                vitals: TrainingExample.HealthVitalFeatures(
                    systolicBloodPressure: TrainingExample.HealthValueFeatures(value: 128, fromUsual: 8),
                    diastolicBloodPressure: nil,
                    bloodGlucose: 105,
                    bloodGlucoseRange: 40,
                    bodyTemperature: 37.1,
                    walkingHeartRate: 98,
                    highestHeartRate: 151,
                    highHeartRateEvents: 1,
                    vo2Max: 38.5,
                    physicalEffort: 3.5,
                    standMinutes: 210,
                    activeEnergy: 540,
                    bodyMassChange: -1.5
                ),
                mind: TrainingExample.HealthMindFeatures(
                    mindfulMinutes: 10,
                    tense: 2,
                    irritable: 0,
                    low: nil,
                    relaxed: 1,
                    aboutWork: 2,
                    aboutHealth: 0,
                    headphoneAudioExposure: 72
                ),
                uvIndex: 6
            )
        )
        let pressure: [Double?] = [1_000] + [Double?](repeating: nil, count: 21)
        let beforeDetail = [Double?](repeating: nil, count: 33 + 22 + 19 + 30)
        let sleep: [Double?] = [8, 1.25, 1.5, 0.5, 1.5, -0.75, 6, 2]
        let symptoms: [Double?] = [2, nil, 1, 3, nil, 1]
        let cycle: [Double?] = [1, 5, nil, 0, nil, nil, 1]
        let diet: [Double?] = [1_800, 60, nil, 220, 70, 65] + [-400, nil, nil, 20, -5, 10] + [7]
        let vitals: [Double?] = [128, 8, nil, nil, 105, 40, 37.1, 98, 151, 1, 38.5, 3.5, 210, 540, -1.5]
        let mind: [Double?] = [10, 2, 0, nil, 1, 2, 0, 72]
        let expectedWithConditions = pressure + beforeDetail + sleep + symptoms + cycle + diet + vitals + mind + [6] + [nil, nil, nil, nil]
        let expectedPressure = pressure

        let actualWithConditions = FeatureVector(features, set: .pressureAndConditions).values
        let actualPressure = FeatureVector(features, set: .pressure).values

        #expect(actualWithConditions == expectedWithConditions)
        #expect(actualPressure == expectedPressure)
    }

    // The movement's four numbers are the widest set's last: the movement, the still share, then each
    // one's change over a day. The pressure alone leaves them out.
    @Test func theWatchsMovementTakesTheLastFourColumnsInItsOrder() {
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil,
            health: TrainingExample.HealthFeatures(uvIndex: 6),
            movement: TrainingExample.MovementFeatures(movement: 24.5, stillShare: 0.25, movementChange: -8, stillShareChange: 0.125)
        )
        let pressure: [Double?] = [1_000] + [Double?](repeating: nil, count: 21)
        let expectedWithConditions: [Double?] = pressure + [Double?](repeating: nil, count: 33 + 22 + 19 + 87) + [6] + [24.5, 0.25, -8, 0.125]
        let expectedPressure = pressure

        let actualWithConditions = FeatureVector(features, set: .pressureAndConditions).values
        let actualPressure = FeatureVector(features, set: .pressure).values

        #expect(actualWithConditions == expectedWithConditions)
        #expect(actualPressure == expectedPressure)
    }

    // Where the holidays aren't known, the holiday's number is missing and the rest of the time is
    // there.
    @Test func anUnknownHolidayIsMissingAndTheRestOfTheTimeIsThere() {
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil,
            time: TrainingExample.TimeFeatures(hourSine: 0, hourCosine: 1, weekdaySine: 0, weekdayCosine: 1, isWeekend: false, isHoliday: nil)
        )
        let expected: [Double?] = [0, 1, 0, 1, 0, nil]

        let actual = Array(FeatureVector(features, set: .pressureAndConditions).values[77 ..< 83])

        #expect(actual == expected)
    }

    // The daylight's four numbers follow the time's six, after the pressure's 22 and the weather's and
    // the air's 55: the day's length, the sunrise, the sunset and whether the sun is up.
    @Test func theDaylightTakesItsFourColumnsInItsOrder() {
        let features = TrainingExample.Features(
            weather: .init(
                level: 1_000,
                rateOfChange: nil,
                threeHourChange: nil,
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: nil
            ),
            barometer: nil,
            daylight: TrainingExample.DaylightFeatures(dayLengthInHours: 12.75, sunrise: 6.5, sunset: 19.25, isSunUp: false)
        )
        let expected: [Double?] = [12.75, 6.5, 19.25, 0]

        let actual = Array(FeatureVector(features, set: .pressureAndConditions).values[83 ..< 87])

        #expect(actual == expected)
    }
}

// How long the insights of a busy year take, in an optimized build: the exact odds ratio of each
// event over hundreds of matched sets is the heaviest work the insights screen does.
//
// Only public API, and no mocks, so the test builds and runs under --config=release. The features
// are drawn from a SwiftPRNG generator through its platform-stable draws, so every run checks the
// same history.

import CalendarService
import Foundation
import Generators
import InsightsModule
import MigraineLog
import Sampling
import Testing
import TrainingSetModule

@Suite("InsightsModule: performance", .timeLimit(.minutes(1)))
struct InsightsPerformanceTests {
    // 365 episodes, one every other day at 09:00 UTC for two years: as often as episodes can come
    // and still leave controls, since a control within a day of any episode is left out (an episode
    // every day leaves none). Every hour of the two years and the four weeks either side has every
    // feature an event reads, each drawn so that every event comes before about a fifth to a third
    // of the hours. So all 27 events are checked, each over about 365 matched sets of four
    // controls (the weeks an odd number away, whose days hold no episode; three for a flow day).
    @Test func aYearsWorthOfEpisodesAgainstEveryEventTakesUnderTwoSeconds() throws {
        let first = Date(timeIntervalSince1970: 1_767_603_600)
        let day: TimeInterval = 86_400
        let starts = (0 ..< 365).map { first.addingTimeInterval(Double(2 * $0) * day) }
        var generator = Xoshiro256StarStar(seed: 60)
        let hours = Int((730 + 56) * 24)
        let examples = (0 ..< hours).map { index in
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013,
                rateOfChange: nil,
                threeHourChange: generator.uniform(in: -5 ..< 5),
                sixHourChange: nil,
                twelveHourChange: nil,
                twentyFourHourChange: generator.uniform(in: -10 ..< 10)
            )
            let barometer = TrainingExample.SeriesFeatures(
                level: 1_010, rateOfChange: nil, threeHourChange: generator.uniform(in: -5 ..< 5), sixHourChange: nil, twelveHourChange: nil,
                twentyFourHourChange: nil
            )
            let conditions = TrainingExample.WeatherConditionsFeatures(
                temperature: TrainingExample.ConditionFeatures(
                    threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: generator.uniform(in: -8 ..< 8)
                ),
                relativeHumidity: TrainingExample.ConditionFeatures(
                    threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: generator.uniform(in: -30 ..< 30)
                ),
                windGusts: TrainingExample.ConditionFeatures(
                    threeHourChange: nil, sixHourChange: nil, twelveHourChange: generator.uniform(in: -30 ..< 30), twentyFourHourChange: nil
                ),
                precipitation: TrainingExample.PrecipitationFeatures(
                    lastHour: 0, threeHourTotal: nil, sixHourTotal: nil, twelveHourTotal: nil, twentyFourHourTotal: generator.uniform(in: 0 ..< 15)
                )
            )
            let airQuality = TrainingExample.AirQualityFeatures(
                pm25: TrainingExample.AirQualityValueFeatures(level: generator.uniform(in: 0 ..< 50), twentyFourHourChange: nil),
                ozone: TrainingExample.AirQualityValueFeatures(level: generator.uniform(in: 0 ..< 200), twentyFourHourChange: nil),
                usAirQualityIndex: TrainingExample.AirQualityValueFeatures(level: generator.uniform(in: 0 ..< 150), twentyFourHourChange: nil),
                grassPollen: TrainingExample.AirQualityValueFeatures(level: generator.uniform(in: 0 ..< 70), twentyFourHourChange: nil)
            )
            // Noon, so the time since food answers too.
            let time = TrainingExample.TimeFeatures(
                hourSine: 0, hourCosine: -1, weekdaySine: 0, weekdayCosine: 1, isWeekend: false, isHoliday: generator.bernoulli(0.2)
            )
            let travel = TrainingExample.TravelFeatures(
                timeZoneShiftOverThreeDays: generator.uniform(in: -3 ..< 3), elevationChangeOverDay: generator.uniform(in: -800 ..< 800)
            )
            let schedule = TrainingExample.ScheduleFeatures(
                today: CalendarDayLoad(bookedHours: generator.uniform(in: 0 ..< 9), timedEvents: 1, allDayEvents: 0),
                tomorrow: CalendarDayLoad(bookedHours: generator.uniform(in: 0 ..< 9), timedEvents: 1, allDayEvents: 0)
            )
            let health = TrainingExample.HealthFeatures(
                sleepHours: generator.uniform(in: 4 ..< 9),
                heartRateVariability: TrainingExample.HealthLevelFeatures(level: generator.uniform(in: 30 ..< 60), twentyFourHourChange: nil),
                restingHeartRate: TrainingExample.HealthLevelFeatures(level: generator.uniform(in: 52 ..< 64), twentyFourHourChange: nil),
                wristTemperature: TrainingExample.HealthLevelFeatures(level: generator.uniform(in: -0.5 ..< 1), twentyFourHourChange: nil),
                steps: generator.uniform(in: 2_000 ..< 12_000),
                caffeine: generator.uniform(in: 0 ..< 400),
                alcoholicBeverages: generator.uniform(in: 0 ..< 4),
                water: generator.uniform(in: 500 ..< 2_500),
                menstrualFlowToday: generator.bernoulli(0.2),
                fatigue: generator.bernoulli(0.1) ? 1 : nil,
                baselines: TrainingExample.HealthBaselines(
                    heartRateVariability: 50, restingHeartRate: 56, wristTemperature: 0, steps: 8_000, caffeine: 100, alcoholicBeverages: 0,
                    water: 2_000
                ),
                sleep: TrainingExample.HealthSleepFeatures(
                    deepSleepHours: 1,
                    deepSleepFromUsual: generator.uniform(in: -1 ..< 0.5),
                    usualDeepSleepHours: 1.5,
                    bedtimeFromUsual: generator.uniform(in: -2 ..< 2),
                    wakeTimeFromUsual: generator.uniform(in: -2 ..< 2),
                    breathingDisturbances: TrainingExample.HealthValueFeatures(value: 5, fromUsual: generator.uniform(in: -3 ..< 8))
                ),
                symptoms: TrainingExample.HealthSymptomFeatures(keepsTrack: true),
                cycle: TrainingExample.HealthCycleFeatures(ovulationTestPositive: generator.bernoulli(0.1)),
                diet: TrainingExample.HealthDietFeatures(
                    sugar: TrainingExample.HealthValueFeatures(value: 60, fromUsual: generator.uniform(in: -40 ..< 80)),
                    sodium: TrainingExample.HealthValueFeatures(value: 3_000, fromUsual: generator.uniform(in: -1_000 ..< 1_500)),
                    hoursSinceFood: generator.uniform(in: 0 ..< 9)
                ),
                vitals: TrainingExample.HealthVitalFeatures(
                    systolicBloodPressure: TrainingExample.HealthValueFeatures(value: 120, fromUsual: generator.uniform(in: -10 ..< 15)),
                    bloodGlucose: generator.uniform(in: 60 ..< 120),
                    highestHeartRate: 140,
                    highHeartRateEvents: generator.bernoulli(0.05) ? 1 : nil
                ),
                mind: TrainingExample.HealthMindFeatures(headphoneAudioExposure: generator.uniform(in: 60 ..< 90)),
                uvIndex: generator.uniform(in: 0 ..< 9)
            )
            return TrainingExample(
                hour: first.addingTimeInterval(Double(index - 28 * 24) * 3_600),
                features: TrainingExample.Features(
                    weather: weather,
                    barometer: barometer,
                    conditions: conditions,
                    airQuality: airQuality,
                    time: time,
                    travel: travel,
                    schedule: schedule,
                    health: health
                ),
                label: false
            )
        }
        let episodes = starts.map { MigraineEntry(start: $0) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let expectedChecked = Exposure.allCases.count
        // A debug build runs the exact odds ratios unoptimized, about 1.3 s here alone and past 2 s on
        // a busy machine, so `just test` checks only that the search doesn't blow up (15 times the
        // release bound) and `just test-release` holds it to 2 s.
        #if DEBUG
        let limit = Duration.seconds(30)
        #else
        let limit = Duration.seconds(2)
        #endif

        let clock = ContinuousClock()
        let began = clock.now
        let actual = try Insights(examples: examples, episodes: episodes, calendar: calendar, now: first.addingTimeInterval(800 * day))
        let took = clock.now - began

        guard case .checked(let checked, _) = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
        #expect(checked == expectedChecked)
        #expect(took < limit, "took \(took)")
    }
}

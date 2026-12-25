// The Health figures before one episode, from the features at its hour given directly, and once
// from a training set built from Health samples, so each usual is read from the days before the
// episode alone. Each test is self-contained; see EpisodeHealthPropertyTests.swift for the property.

import BarometerService
import Foundation
import HealthService
import MigraineLog
import PressureHistory
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: the Health figures before an episode")
struct EpisodeHealthTests {
    @Test func stressGivesTheHeartRateVariabilityTheRestingHeartRateAndTheSleepBesideTheirUsual() throws {
        let health = TrainingExample.HealthFeatures(
            sleepHours: 5.5,
            heartRateVariability: TrainingExample.HealthLevelFeatures(level: 38, twentyFourHourChange: -6),
            restingHeartRate: TrainingExample.HealthLevelFeatures(level: 64, twentyFourHourChange: nil),
            baselines: TrainingExample.HealthBaselines(heartRateVariability: 52, restingHeartRate: 58),
            sleep: TrainingExample.HealthSleepFeatures(deepSleepHours: 1, awakeHours: 0.5, bedtimeFromUsual: 1)
        )
        let expectedNoted: [Trigger] = [.stress]
        let expectedFigures = [
            HealthFigure(measure: .heartRateVariability, value: 38, usual: 52),
            HealthFigure(measure: .restingHeartRate, value: 64, usual: 58),
            HealthFigure(measure: .sleep, value: 5.5, usual: nil)
        ]

        let actual = try #require(EpisodeHealth(noted: [.stress, .alcohol], health: health))

        #expect(actual.noted == expectedNoted)
        #expect(actual.figures == expectedFigures)
    }

    @Test func poorSleepGivesTheNightInDetailTheDeepSleepOfTheNightItsUsualIsComparedWith() throws {
        let health = TrainingExample.HealthFeatures(
            sleepHours: 5.5,
            heartRateVariability: TrainingExample.HealthLevelFeatures(level: 38, twentyFourHourChange: nil),
            baselines: TrainingExample.HealthBaselines(heartRateVariability: 52),
            sleep: TrainingExample.HealthSleepFeatures(
                deepSleepHours: 0.9,
                deepSleepFromUsual: -0.5,
                usualDeepSleepHours: 1.25,
                awakeHours: 0.4,
                bedtimeFromUsual: 1.2,
                wakeTimeFromUsual: -0.7
            )
        )
        let expectedNoted: [Trigger] = [.poorSleep]
        let expectedFigures = [
            HealthFigure(measure: .sleep, value: 5.5, usual: nil),
            HealthFigure(measure: .deepSleep, value: 0.75, usual: 1.25),
            HealthFigure(measure: .awake, value: 0.4, usual: nil),
            HealthFigure(measure: .bedtime, value: 1.2, usual: nil),
            HealthFigure(measure: .wakeTime, value: -0.7, usual: nil)
        ]

        let actual = try #require(EpisodeHealth(noted: [.poorSleep], health: health))

        #expect(actual.noted == expectedNoted)
        #expect(actual.figures == expectedFigures)
    }

    @Test func bothNotedGiveEveryFigureOnceInOneOrder() throws {
        let health = TrainingExample.HealthFeatures(
            sleepHours: 7,
            heartRateVariability: TrainingExample.HealthLevelFeatures(level: 45, twentyFourHourChange: nil),
            restingHeartRate: TrainingExample.HealthLevelFeatures(level: 60, twentyFourHourChange: nil),
            sleep: TrainingExample.HealthSleepFeatures(awakeHours: 0.25)
        )
        let expectedNoted: [Trigger] = [.poorSleep, .stress]
        let expectedMeasures: [HealthFigure.Measure] = [.heartRateVariability, .restingHeartRate, .sleep, .awake]

        let actual = try #require(EpisodeHealth(noted: [.stress, .poorSleep], health: health))

        #expect(actual.noted == expectedNoted)
        #expect(actual.figures.map(\.measure) == expectedMeasures)
    }

    @Test func noFigureWithoutStressOrPoorSleepNoted() {
        let health = TrainingExample.HealthFeatures(
            sleepHours: 5,
            heartRateVariability: TrainingExample.HealthLevelFeatures(level: 38, twentyFourHourChange: nil)
        )

        let actualOthers = EpisodeHealth(noted: [.alcohol, .caffeine, .period], health: health)
        let actualNone = EpisodeHealth(noted: [], health: health)

        #expect(actualOthers == nil)
        #expect(actualNone == nil)
    }

    // Health holding nothing of what bears on the trigger gives no figures at all, never zeros.
    @Test func noFigureWhenHealthHoldsNoneOfThem() {
        let health = TrainingExample.HealthFeatures(
            steps: 4_000,
            baselines: TrainingExample.HealthBaselines(heartRateVariability: 52, restingHeartRate: 58),
            sleep: TrainingExample.HealthSleepFeatures(usualDeepSleepHours: 1.1)
        )

        let actual = EpisodeHealth(noted: [.stress, .poorSleep], health: health)

        #expect(actual == nil)
    }

    @Test func aMissingFigureIsLeftOutAndAMissingUsualStaysMissing() throws {
        let health = TrainingExample.HealthFeatures(
            restingHeartRate: TrainingExample.HealthLevelFeatures(level: 61, twentyFourHourChange: nil),
            baselines: TrainingExample.HealthBaselines(heartRateVariability: 52)
        )
        let expected = [HealthFigure(measure: .restingHeartRate, value: 61, usual: nil)]

        let actual = try #require(EpisodeHealth(noted: [.stress], health: health))

        #expect(actual.figures == expected)
    }

    // Before noon the night against its usual isn't known, so the main sleep's deep sleep stands alone.
    @Test func deepSleepWithoutItsUsualIsTheMainSleepsAlone() throws {
        let health = TrainingExample.HealthFeatures(
            sleep: TrainingExample.HealthSleepFeatures(deepSleepHours: 0.8, usualDeepSleepHours: 1.2)
        )
        let expected = [HealthFigure(measure: .deepSleep, value: 0.8, usual: nil)]

        let actual = try #require(EpisodeHealth(noted: [.poorSleep], health: health))

        #expect(actual.figures == expected)
    }

    // A difference of exactly 0 is a figure, the night at its usual time, not a missing one.
    @Test func aBedtimeAtTheUsualTimeIsKept() throws {
        let health = TrainingExample.HealthFeatures(sleep: TrainingExample.HealthSleepFeatures(bedtimeFromUsual: 0))
        let expected = [HealthFigure(measure: .bedtime, value: 0, usual: nil)]

        let actual = try #require(EpisodeHealth(noted: [.poorSleep], health: health))

        #expect(actual.figures == expected)
    }

    @Test func aValueThatIsNotFiniteIsLeftOutAndSoIsSuchAUsual() throws {
        let health = TrainingExample.HealthFeatures(
            sleepHours: .nan,
            heartRateVariability: TrainingExample.HealthLevelFeatures(level: 40, twentyFourHourChange: nil),
            restingHeartRate: TrainingExample.HealthLevelFeatures(level: .infinity, twentyFourHourChange: nil),
            baselines: TrainingExample.HealthBaselines(heartRateVariability: .infinity, restingHeartRate: 58)
        )
        let expected = [HealthFigure(measure: .heartRateVariability, value: 40, usual: nil)]

        let actual = try #require(EpisodeHealth(noted: [.stress], health: health))

        #expect(actual.figures == expected)
    }

    // Hourly weather over 60 days and a heart rate variability recorded at 06:00 each day: 50 ms on
    // every day before the migraine, 40 on its morning and 10 on every day after. The migraine,
    // noted with stress, is logged at 12:20 on day 45; another, with nothing noted, at
    // 12:20 on day 30. The level is that morning's, and the usual the median of the days before
    // alone, so none of the days after moves it.
    @Test func theUsualIsWorkedOutFromTheDaysBeforeTheEpisodeAlone() throws {
        let midnight = Date(timeIntervalSince1970: 1_767_225_600)
        let day: TimeInterval = 86_400
        let entries = (0 ..< 60 * 24).map { index in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(index) * 3_600),
                source: .weather
            ))
        }
        let samples = (0 ..< 60).map { index in
            let morning = midnight.addingTimeInterval(Double(index) * day + 6 * 3_600)
            let value: Double = index < 45 ? 50 : index == 45 ? 40 : 10
            return HealthSample(start: morning.addingTimeInterval(-60), end: morning, value: value)
        }
        let noted = midnight.addingTimeInterval(45 * day + 12 * 3_600 + 1_200)
        let plain = midnight.addingTimeInterval(30 * day + 12 * 3_600 + 1_200)
        let episodes = [
            MigraineEntry(start: noted).replacingTriggers(with: Triggers([.stress])),
            MigraineEntry(start: plain)
        ]
        let trainingSet = try TrainingSet(
            entries: entries,
            migraineStarts: episodes.map(\.start),
            hours: midnight ..< midnight.addingTimeInterval(60 * day),
            health: HealthSamples([.heartRateVariability: samples])
        )
        let expected: [Date: EpisodeHealth] = [
            noted: EpisodeHealth(noted: [.stress], figures: [HealthFigure(measure: .heartRateVariability, value: 40, usual: 50)])
        ]

        let actual = try Insights(
            examples: trainingSet.examples,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: midnight.addingTimeInterval(60 * day),
            loggingStart: midnight
        )

        #expect(actual.weatherAround?.episodes.map(\.start) == [noted, plain])
        #expect(actual.episodeHealth == expected)
    }

    @Test func noHealthSharedGivesNoFiguresAroundAnyEpisode() throws {
        let midnight = Date(timeIntervalSince1970: 1_767_225_600)
        let day: TimeInterval = 86_400
        let entries = (0 ..< 60 * 24).map { index in
            PressureHistoryEntry.reading(PressureReading(
                pressure: Measurement(value: 1_013, unit: .hectopascals),
                timestamp: midnight.addingTimeInterval(Double(index) * 3_600),
                source: .weather
            ))
        }
        let start = midnight.addingTimeInterval(45 * day + 12 * 3_600)
        let episodes = [MigraineEntry(start: start).replacingTriggers(with: Triggers([.stress, .poorSleep]))]
        let trainingSet = try TrainingSet(entries: entries, migraineStarts: [start], hours: midnight ..< midnight.addingTimeInterval(60 * day))

        let actual = try Insights(
            examples: trainingSet.examples,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: midnight.addingTimeInterval(60 * day),
            loggingStart: midnight
        )

        #expect(actual.weatherAround?.episodes.count == 1)
        #expect(actual.episodeHealth.isEmpty)
    }
}

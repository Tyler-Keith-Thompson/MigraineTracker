// Insights with the Health events, over synthetic histories in GMT: training examples only at the
// hours the episodes, their controls and their ordinary days read. Each test is self-contained.

import Foundation
import MigraineLog
import Testing
import TrainingSetModule
@testable import InsightsModule

@Suite("InsightsModule: insights with Health", .timeLimit(.minutes(1)))
struct HealthInsightsTests {
    // A 28-day cycle, flow on its first five days, and a migraine at 10:20 on the first day of every
    // other cycle, six in all. Weeks 1 to 3 either side fall on days 7, 14 and 21 of a cycle, none a
    // flow day; week 4 falls on the next or the last cycle's first day, a flow day with no migraine.
    // Compared with weeks 1 to 3 alone, the flow came before all 6 and none of their 36 controls, so
    // p = (1/7)^6; with week 4 too, 12 of 48 controls would have been flow days as well. Only the flow
    // has data.
    @Test func aMenstrualPatternInATwentyEightDayCycleIsFound() throws {
        let cycleStart: TimeInterval = 1_767_225_600
        let day: TimeInterval = 86_400
        let examples = (-35 ... 320).map { index in
            let cycleDay = (index % 28 + 28) % 28
            return TrainingExample(
                hour: Date(timeIntervalSince1970: cycleStart + Double(index) * day + 10 * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    health: TrainingExample.HealthFeatures(menstrualFlowToday: cycleDay < 5)
                ),
                label: false
            )
        }
        let episodes = (0 ..< 6).map { cycle in
            MigraineEntry(start: Date(timeIntervalSince1970: cycleStart + Double(56 * cycle) * day + 10 * 3_600 + 20 * 60))
        }
        let expectedPValue: Double = pow(1.0 / 7, 6)

        let actual = try Insights(
            examples: examples,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: cycleStart + 400 * day)
        )

        guard case .checked(let count, let patterns) = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
        #expect(count == 1)
        let pattern = try #require(patterns.first)
        #expect(patterns.count == 1)
        #expect(pattern.exposure == .menstrualFlow)
        #expect(pattern.exposedEpisodes == 6)
        #expect(pattern.episodesWithData == 6)
        #expect(pattern.exposedControls == 0)
        #expect(pattern.controlsWithData == 36)
        #expect(abs(pattern.oddsRatio.pValue - expectedPValue) < 1e-15)
    }

    // Six episodes, the weather's fall before five, as InsightsTests' pattern past the correction at
    // 10%: p = 1/27, past Benjamini-Hochberg over the 2 events with data (its step 0.05). The Health
    // data says nothing, so no Health event is checked and the result is the same.
    @Test func withNoHealthDataTheResultIsTheSameAsWithoutTheHealthEvents() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let starts = (0 ..< 6).map { first.addingTimeInterval(Double($0) * 30 * 86_400 + 20 * 60) }
        func example(at date: Date, change: Double) -> TrainingExample {
            let hour = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
            )
            return TrainingExample(
                hour: hour,
                features: TrainingExample.Features(weather: weather, barometer: nil, health: TrainingExample.HealthFeatures()),
                label: false
            )
        }
        let week: TimeInterval = 7 * 86_400
        let cases = starts.enumerated().map { index, start in example(at: start, change: index == 5 ? -1 : -8) }
        let controls: [TrainingExample] = starts.enumerated().flatMap { index, start in
            let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
            return weeks.map { weeks in
                let fell = (index < 3 && (weeks == 1 || weeks == 2)) || index == 3 || index == 4
                return example(at: start.addingTimeInterval(weeks * week), change: fell ? -7 : -1)
            }
        }
        let episodes = starts.map { MigraineEntry(start: $0) }
        let expectedExposures: [Exposure] = [.weatherPressureFellOverDay]

        let actual = try Insights(
            examples: cases + controls,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        guard case .checked(let count, let patterns) = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
        #expect(count == 2)
        #expect(patterns.map(\.exposure) == expectedExposures)
    }

    // The same six episodes, each hour now with a value for every Health event, none of them
    // present: 8 more events checked, 10 in all. The fall's p = 1/27 now stands first of 10 and
    // needs 0.01 to pass the correction, so nothing stands out: every Health event with data counts
    // in the correction as in the count.
    @Test func everyHealthEventWithDataCountsInTheCorrectionAndTheCount() throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let starts = (0 ..< 6).map { first.addingTimeInterval(Double($0) * 30 * 86_400 + 20 * 60) }
        let health = TrainingExample.HealthFeatures(
            sleepHours: 8,
            heartRateVariability: TrainingExample.HealthLevelFeatures(level: 50, twentyFourHourChange: nil),
            restingHeartRate: TrainingExample.HealthLevelFeatures(level: 60, twentyFourHourChange: nil),
            wristTemperature: TrainingExample.HealthLevelFeatures(level: 34, twentyFourHourChange: nil),
            steps: 8_000,
            caffeine: 100,
            alcoholicBeverages: 1,
            menstrualFlowToday: false,
            baselines: TrainingExample.HealthBaselines(
                heartRateVariability: 50, restingHeartRate: 60, wristTemperature: 34, steps: 8_000, caffeine: 100, alcoholicBeverages: 1
            )
        )
        func example(at date: Date, change: Double) -> TrainingExample {
            let hour = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
            )
            return TrainingExample(hour: hour, features: TrainingExample.Features(weather: weather, barometer: nil, health: health), label: false)
        }
        let week: TimeInterval = 7 * 86_400
        let cases = starts.enumerated().map { index, start in example(at: start, change: index == 5 ? -1 : -8) }
        let controls: [TrainingExample] = starts.enumerated().flatMap { index, start in
            let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
            return weeks.map { weeks in
                let fell = (index < 3 && (weeks == 1 || weeks == 2)) || index == 3 || index == 4
                return example(at: start.addingTimeInterval(weeks * week), change: fell ? -7 : -1)
            }
        }
        let episodes = starts.map { MigraineEntry(start: $0) }
        let expected = PatternSearch.checked(count: 10, patterns: [])

        let actual = try Insights(
            examples: cases + controls,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        #expect(actual.search == expected)
    }

    // One migraine at 10:20 on the first day of the fourth cycle (day 84). Its 90 days before reach
    // back past the history, which starts at day 0, so its ordinary days are days 0 to 83, flow on 15
    // of them (the first five of three cycles): under a quarter, so the flow before it is an early
    // sign, and nothing else has data.
    @Test func aFlowDayBeforeTheLatestMigraineIsAnEarlySign() throws {
        let cycleStart: TimeInterval = 1_767_225_600
        let day: TimeInterval = 86_400
        let examples = (0 ... 90).map { index in
            TrainingExample(
                hour: Date(timeIntervalSince1970: cycleStart + Double(index) * day + 10 * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    health: TrainingExample.HealthFeatures(menstrualFlowToday: index % 28 < 5)
                ),
                label: false
            )
        }
        let start = Date(timeIntervalSince1970: cycleStart + 84 * day + 10 * 3_600 + 20 * 60)
        let expected = EarlyLook(
            starts: [start],
            signs: [EarlySign(exposure: .menstrualFlow, episodeStarts: [start], baseRate: BaseRate(ordinaryDays: 84, exposedOrdinaryDays: 15))]
        )

        let actual = try Insights(
            examples: examples,
            episodes: [MigraineEntry(start: start)],
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: cycleStart + 91 * day)
        )

        #expect(actual.earlyLook == expected)
    }

    // A 28-day cycle with a positive ovulation test on days 13 and 14, and a migraine at 10:20 on day
    // 14 of every other cycle, six in all. Weeks 1 to 3 either side fall on days 7, 0 and 21 or 21,
    // 0 and 7, none within the test's two days; week 4 falls on the next or the last cycle's day 14.
    // Compared with weeks 1 to 3 alone, the test came before all 6 and none of their 36 controls, as
    // a flow day does. Only the test has data.
    @Test func anOvulationPatternIsComparedWithTheFirstThreeWeeksAlone() throws {
        let cycleStart: TimeInterval = 1_767_225_600
        let day: TimeInterval = 86_400
        let examples = (-35 ... 340).map { index in
            let cycleDay = (index % 28 + 28) % 28
            return TrainingExample(
                hour: Date(timeIntervalSince1970: cycleStart + Double(index) * day + 10 * 3_600),
                features: TrainingExample.Features(
                    weather: TrainingExample.SeriesFeatures(
                        level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: nil
                    ),
                    barometer: nil,
                    health: TrainingExample.HealthFeatures(
                        cycle: TrainingExample.HealthCycleFeatures(ovulationTestPositive: cycleDay == 13 || cycleDay == 14)
                    )
                ),
                label: false
            )
        }
        let episodes = (0 ..< 6).map { cycle in
            MigraineEntry(start: Date(timeIntervalSince1970: cycleStart + Double(56 * cycle + 14) * day + 10 * 3_600 + 20 * 60))
        }

        let actual = try Insights(
            examples: examples,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: cycleStart + 420 * day)
        )

        guard case .checked(let count, let patterns) = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
        #expect(count == 1)
        let pattern = try #require(patterns.first)
        #expect(pattern.exposure == .positiveOvulationTest)
        #expect(pattern.exposedEpisodes == 6)
        #expect(pattern.exposedControls == 0)
        #expect(pattern.controlsWithData == 36)
    }

    // The six episodes of the weather's fall, each hour with fatigue noted, food logged and a heart
    // rate notification, but none of what those events need to answer: the person hasn't noted a
    // symptom in the two months before, the hour has no place on the clock, and the heart wasn't
    // measured. None of them is checked, so the count stays at the weather's 2; once the person
    // keeps track of their symptoms, the prodrome is checked, 3 in all.
    @Test(arguments: [(false, 2), (true, 3)])
    func anEventOfHealthsDetailWithoutWhatItNeedsIsNeitherCheckedNorCounted(keepsTrack: Bool, expectedCount: Int) throws {
        let first = Date(timeIntervalSince1970: 1_767_607_200)
        let starts = (0 ..< 6).map { first.addingTimeInterval(Double($0) * 30 * 86_400 + 20 * 60) }
        let health = TrainingExample.HealthFeatures(
            fatigue: 1,
            symptoms: TrainingExample.HealthSymptomFeatures(keepsTrack: keepsTrack),
            diet: TrainingExample.HealthDietFeatures(hoursSinceFood: 8),
            vitals: TrainingExample.HealthVitalFeatures(highHeartRateEvents: 1)
        )
        func example(at date: Date, change: Double) -> TrainingExample {
            let hour = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 3_600).rounded(.down) * 3_600)
            let weather = TrainingExample.SeriesFeatures(
                level: 1_013, rateOfChange: nil, threeHourChange: nil, sixHourChange: nil, twelveHourChange: nil, twentyFourHourChange: change
            )
            return TrainingExample(hour: hour, features: TrainingExample.Features(weather: weather, barometer: nil, health: health), label: false)
        }
        let week: TimeInterval = 7 * 86_400
        let cases = starts.enumerated().map { index, start in example(at: start, change: index == 5 ? -1 : -8) }
        let controls: [TrainingExample] = starts.enumerated().flatMap { index, start in
            let weeks: [Double] = [-4, -3, -2, -1, 1, 2, 3, 4]
            return weeks.map { weeks in
                let fell = (index < 3 && (weeks == 1 || weeks == 2)) || index == 3 || index == 4
                return example(at: start.addingTimeInterval(weeks * week), change: fell ? -7 : -1)
            }
        }
        let episodes = starts.map { MigraineEntry(start: $0) }

        let actual = try Insights(
            examples: cases + controls,
            episodes: episodes,
            calendar: TrainingSet.gregorianInGMT,
            now: Date(timeIntervalSince1970: 1_800_000_000)
        )

        guard case .checked(let count, _) = actual.search else {
            Issue.record("Expected a search done, got \(actual.search)")
            return
        }
        #expect(count == expectedCount)
    }
}
